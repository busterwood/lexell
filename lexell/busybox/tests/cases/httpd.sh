## httpd serves a file [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
srv -h www
get /hello.txt
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd serves the index page [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
srv -h www
get /
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd serves a subdirectory index [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
srv -h www
get /dir/
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd redirects a directory without a slash [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
srv -h www
get /dir
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd redirect keeps the query [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
srv -h www
get '/dir?a=1&b=2'
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd directory without an index is not found [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
srv -h www
get /empty/
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd missing file is not found [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
srv -h www
get /nosuch.txt
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd HEAD [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
srv -h www
head /hello.txt
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd HEAD of a missing file [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
srv -h www
head /nosuch
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd HEAD of the index [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
srv -h www
head /
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd unknown mime type has no content type [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
srv -h www
get /file.xyz
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd file without an extension [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
srv -h www
get /noext
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd mime types of the built-in table [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
srv -h www
for f in txt h c cc cpp htm jpg jpeg gif svg wav avi mov qt mpe mpeg mid midi mp3 av cp hh; do echo "== $f"; head /a.$f | grep -i content-type; done; get /style.css | grep -i content-type; get /app.js | grep -i content-type; get /pic.png | grep -i content-type
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd file name with an encoded space [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
srv -h www
get /sp%20ace.txt
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd big file [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
srv -h www
get /big.txt | md5sum
get /big.txt | head -12
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd a request with a query to a file [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
srv -h www
get '/hello.txt?x=1'
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd empty header lines end the request [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
srv -h www
req $PORT 'GET /hello.txt HTTP/1.1\r\nHost: x\r\nX-A: b\r\n\r\n'
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd bare newlines are accepted [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
srv -h www
req $PORT 'GET /hello.txt HTTP/1.0\n\n'
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd HTTP/1.0 request [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
srv -h www
req $PORT 'GET /hello.txt HTTP/1.0\r\n\r\n'
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd request line without headers end then EOF [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
srv -h www
req $PORT 'GET /hello.txt HTTP/1.1\r\n'
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd URL traversal is rejected [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
srv -h www
get /../etc/passwd
get /dir/../../x
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd dot segments are collapsed [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
srv -h www
get /dir/../hello.txt
get /./hello.txt
get //hello.txt
get /dir/./data.txt
get /dir//data.txt
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd dots in the middle [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
srv -h www
get /dir/..
get /dir/../
get /dir/.
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd bad percent escape [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
srv -h www
get /hello%zz.txt
get /hello%4.txt
get /hello%
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd encoded slash is not found [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
srv -h www
get /dir%2fdata.txt
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd encoded NUL is not found [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
srv -h www
get /hello.txt%00
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd percent decoding of plain characters [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
srv -h www
get /%68ello.txt
get /hello%2Etxt
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd plus is not a space in a path [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
srv -h www
get /sp+ace.txt
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd no HTTP version [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
srv -h www
req $PORT 'GET /hello.txt\r\n\r\n'
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd bad HTTP token [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
srv -h www
req $PORT 'GET /hello.txt FTP/1.1\r\n\r\n'
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd no space after the method [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
srv -h www
req $PORT 'GET\r\n\r\n'
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd URL not starting with a slash [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
srv -h www
req $PORT 'GET hello.txt HTTP/1.1\r\n\r\n'
req $PORT 'GET * HTTP/1.1\r\n\r\n'
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd lowercase method [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
srv -h www
req $PORT 'get /hello.txt HTTP/1.1\r\n\r\n'
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd POST to a file [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
srv -h www
req $PORT 'POST /hello.txt HTTP/1.1\r\nContent-Length: 3\r\n\r\nabc'
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd other methods [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
srv -h www
for m in PUT DELETE OPTIONS PATCH TRACE CONNECT; do req $PORT "$m /hello.txt HTTP/1.1\r\n\r\n"; done
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd long method [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
srv -h www
req $PORT 'ABCDEFGHIJKLMNOPQRSTUV /hello.txt HTTP/1.1\r\n\r\n'
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd control character in a header [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
srv -h www
req $PORT 'GET /hello.txt HTTP/1.1\r\nX: a\x01b\r\n\r\n'
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd tab in a header is fine [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
srv -h www
req $PORT 'GET /hello.txt HTTP/1.1\r\nX:\ta\r\n\r\n'
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd control character in the request line [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
srv -h www
req $PORT 'GET /hel\x07lo.txt HTTP/1.1\r\n\r\n'
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd a very long URL [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
srv -h www
u=$(python3 -c "print('/' + 'a' * 9000)"); req $PORT "GET $u HTTP/1.1\r\n\r\n" | head -c 300
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd a long header line [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
srv -h www
h=$(python3 -c "print('X: ' + 'a' * 9000)"); req $PORT "GET /hello.txt HTTP/1.1\r\n$h\r\n\r\n" | head -c 300
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd an empty connection [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
srv -h www
python3 -c "import socket; s=socket.create_connection(('127.0.0.1',8080)); s.close()"
sleep 0.2
echo ok
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd slow request is assembled [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
srv -h www
req $PORT 'GET /hello.txt HTTP/1.1\r\n\r\n' 0.05
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd serves several clients [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
srv -h www
for i in 1 2 3 4 5; do get /hello.txt | head -1; done
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd Last-Modified and ETag [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
srv -h www
head /hello.txt | grep -E 'Last-Modified|ETag|Content-Length'
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd If-None-Match gives 304 [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
srv -h www
e=$(head /hello.txt | grep ETag | sed 's/ETag: //; s/\\r//'); echo "etag=$e"; get /hello.txt "If-None-Match: $e\r\n"
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd If-None-Match with a list [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
srv -h www
e=$(head /hello.txt | grep ETag | sed 's/ETag: //; s/\\r//'); get /hello.txt "If-None-Match: \"zz\", $e\r\n"
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd If-None-Match that does not match [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
srv -h www
get /hello.txt 'If-None-Match: "nothing"\r\n'
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd header names are case-insensitive [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
srv -h www
e=$(head /hello.txt | grep ETag | sed 's/ETag: //; s/\\r//'); get /hello.txt "if-none-match: $e\r\n"
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd range from-to [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
srv -h www
get /hello.txt 'Range: bytes=0-4\r\n'
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd range open end [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
srv -h www
get /hello.txt 'Range: bytes=10-\r\n'
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd range from the middle [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
srv -h www
get /hello.txt 'Range: bytes=5-9\r\n'
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd range one byte [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
srv -h www
get /hello.txt 'Range: bytes=0-0\r\n'
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd range end beyond the file [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
srv -h www
get /hello.txt 'Range: bytes=0-999999\r\n'
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd range start beyond the file [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
srv -h www
get /hello.txt 'Range: bytes=999999-\r\n'
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd range end before start [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
srv -h www
get /hello.txt 'Range: bytes=9-3\r\n'
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd range suffix form [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
srv -h www
get /hello.txt 'Range: bytes=-5\r\n'
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd range garbage [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
srv -h www
get /hello.txt 'Range: bytes=abc\r\n'
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd range other unit [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
srv -h www
get /hello.txt 'Range: items=0-4\r\n'
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd range no dash [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
srv -h www
get /hello.txt 'Range: bytes=5\r\n'
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd range bad end [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
srv -h www
get /hello.txt 'Range: bytes=3-x\r\n'
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd range whitespace [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
srv -h www
get /hello.txt 'Range: bytes= 3-5\r\n'
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd range multiple ranges [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
srv -h www
get /hello.txt 'Range: bytes=0-1,3-4\r\n'
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd range exact end [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
srv -h www
get /hello.txt 'Range: bytes=0-5\r\n'
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd range on a HEAD [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
srv -h www
head /hello.txt 'Range: bytes=1-3\r\n'
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd range of the big file [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
srv -h www
get /big.txt 'Range: bytes=100-199\r\n' | md5sum
get /big.txt 'Range: bytes=100-199\r\n' | head -8
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd range on an error page [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
srv -h www
get /nosuch 'Range: bytes=1-3\r\n'
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd serves the gzip file when accepted [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
srv -h www
printf 'gzdata' > www/hello.txt.gz; touch -d '2021-01-02 03:04:05 UTC' www/hello.txt.gz
get /hello.txt 'Accept-Encoding: gzip, deflate\r\n'
get /hello.txt 'Accept-Encoding: deflate\r\n'
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd gzip with a range sends all [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
srv -h www
printf 'gzdata' > www/hello.txt.gz
get /hello.txt 'Accept-Encoding: gzip\r\nRange: bytes=1-2\r\n'
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd gzip for a file with no gz twin [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
srv -h www
get /big.txt 'Accept-Encoding: gzip\r\n' | head -8
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd -c config: index page [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
printf 'alt\n' > www/alt.htm
cat > h.conf <<'EOF_CONF'
I:alt.htm
EOF_CONF
srv -h www -c $PWD/h.conf
get /
get /dir/
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd config: mime types [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
cat > h.conf <<'EOF_CONF'
.xyz:application/x-test
.au:audio/basic
.txt:text/x-override
EOF_CONF
srv -h www -c $PWD/h.conf
get /file.xyz | grep -i content-type
get /hello.txt | grep -i content-type
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd config: mime type of the first matching line wins [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
cat > h.conf <<'EOF_CONF'
.xyz:a/first
.xyz:a/second
EOF_CONF
srv -h www -c $PWD/h.conf
get /file.xyz | grep -i content-type
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd config: comments and whitespace [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
cat > h.conf <<'EOF_CONF'
# comment
  .xyz : application/x-t  # trailing

	.au:audio/basic

EOF_CONF
srv -h www -c $PWD/h.conf
get /file.xyz | grep -i content-type
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd config: error lines [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
cat > h.conf <<'EOF_CONF'
junk
Z:foo
:x
I:
.xyz
E99:x
A:1.2.3

EOF_CONF
srv -h www -c $PWD/h.conf
get /hello.txt | head -1
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd config: home directory [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
cat > h.conf <<'EOF_CONF'
H:www/dir
EOF_CONF
srv -c $PWD/h.conf
get /data.txt
get /hello.txt
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd config: error page [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
printf 'custom 404\n' > www/e404.html
cat > h.conf <<'EOF_CONF'
E404:/e404.html
EOF_CONF
srv -h www -c $PWD/h.conf
get /nosuch
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd config: error page relative to home [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
printf 'custom 404\n' > www/e404.html
cat > h.conf <<'EOF_CONF'
E404:e404.html
EOF_CONF
srv -h www -c $PWD/h.conf
get /nosuch
head /nosuch
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd config: error page that is missing [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
cat > h.conf <<'EOF_CONF'
E404:/nonexistent.html
EOF_CONF
srv -h www -c $PWD/h.conf
get /nosuch
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd config: error page for 403 [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
printf 'custom 403\n' > www/e403.html
cat > h.conf <<'EOF_CONF'
E403:/e403.html
D:*
EOF_CONF
srv -h www -c $PWD/h.conf
get /hello.txt
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd config: error page for 401 [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
printf 'custom 401\n' > www/e401.html
cat > h.conf <<'EOF_CONF'
E401:/e401.html
/priv:u:p
EOF_CONF
srv -h www -c $PWD/h.conf
get /priv/secret.txt
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd config: error page status for an unknown code is ignored [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
cat > h.conf <<'EOF_CONF'
E999:/x.html
EOF_CONF
srv -h www -c $PWD/h.conf
get /nosuch | head -1
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd -c with a missing file [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
bb httpd -f -p $PORT -h www -c nosuch.conf 2>&1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## httpd httpd.conf in the home directory is used without -c [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
cat > www/httpd.conf <<'EOF_CONF'
.xyz:application/x-home
EOF_CONF
srv -h www
get /file.xyz | grep -i content-type
get /httpd.conf
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd ./httpd.conf fallback ignores some directives [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
printf 'e\n' > www/e404.html
cat > httpd.conf <<'EOF_CONF'
H:www/dir
E404:/e404.html
.xyz:a/b
EOF_CONF
srv -h www
get /file.xyz | grep -i content-type
get /nosuch | head -3
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd protects httpd.conf in subdirectories [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
cat > www/dir/httpd.conf <<'EOF_CONF'
.xyz:a/b
EOF_CONF
srv -h www
get /dir/httpd.conf
get /dir/data.txt
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd allow all then deny loopback [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
cat > h.conf <<'EOF_CONF'
D:127.0.0.1
EOF_CONF
srv -h www -c $PWD/h.conf
get /hello.txt
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd deny all but allow loopback [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
cat > h.conf <<'EOF_CONF'
A:127.0.0.1
D:*
EOF_CONF
srv -h www -c $PWD/h.conf
get /hello.txt | head -1
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd deny all [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
cat > h.conf <<'EOF_CONF'
D:*
EOF_CONF
srv -h www -c $PWD/h.conf
get /hello.txt
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd allow other network then deny all [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
cat > h.conf <<'EOF_CONF'
A:10.0.0.0/8
D:*
EOF_CONF
srv -h www -c $PWD/h.conf
get /hello.txt | head -1
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd prefix allow [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
cat > h.conf <<'EOF_CONF'
A:127.
D:*
EOF_CONF
srv -h www -c $PWD/h.conf
get /hello.txt | head -1
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd mask allow [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
cat > h.conf <<'EOF_CONF'
A:127.0.0.0/8
D:*
EOF_CONF
srv -h www -c $PWD/h.conf
get /hello.txt | head -1
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd dotted mask [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
cat > h.conf <<'EOF_CONF'
A:127.0.0.0/255.0.0.0
D:*
EOF_CONF
srv -h www -c $PWD/h.conf
get /hello.txt | head -1
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd mask /32 and /0 [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
cat > h.conf <<'EOF_CONF'
D:127.0.0.1/32
EOF_CONF
srv -h www -c $PWD/h.conf
get /hello.txt | head -1
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd deny with /0 [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
cat > h.conf <<'EOF_CONF'
D:1.2.3.4/0
EOF_CONF
srv -h www -c $PWD/h.conf
get /hello.txt | head -1
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd deny beats allow [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
cat > h.conf <<'EOF_CONF'
A:127.0.0.1
D:127.0.0.1
EOF_CONF
srv -h www -c $PWD/h.conf
get /hello.txt | head -1
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd bad IP in the ACL denies [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
cat > h.conf <<'EOF_CONF'
A:999.1.1.1
EOF_CONF
srv -h www -c $PWD/h.conf
get /hello.txt | head -1
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd bad mask in the ACL denies [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
cat > h.conf <<'EOF_CONF'
A:127.0.0.1/33
EOF_CONF
srv -h www -c $PWD/h.conf
get /hello.txt | head -1
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd bad mask text denies [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
cat > h.conf <<'EOF_CONF'
A:127.0.0.1/x
EOF_CONF
srv -h www -c $PWD/h.conf
get /hello.txt | head -1
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd dotted mask with junk denies [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
cat > h.conf <<'EOF_CONF'
A:127.0.0.1/255.0.0
EOF_CONF
srv -h www -c $PWD/h.conf
get /hello.txt | head -1
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd empty mask denies [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
cat > h.conf <<'EOF_CONF'
A:127.0.0.1/
EOF_CONF
srv -h www -c $PWD/h.conf
get /hello.txt | head -1
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd allow a/deny d words [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
cat > h.conf <<'EOF_CONF'
allow:127.0.0.1
deny:*
EOF_CONF
srv -h www -c $PWD/h.conf
get /hello.txt | head -1
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd lowercase a and d [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
cat > h.conf <<'EOF_CONF'
a:127.0.0.1
d:*
EOF_CONF
srv -h www -c $PWD/h.conf
get /hello.txt | head -1
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd ACL via IPv6 mapped address [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
cat > h.conf <<'EOF_CONF'
D:127.0.0.1
EOF_CONF
bb httpd -f -p $PORT -h www -c $PWD/h.conf 2>err.txt & SP=$!
waitlisten $PORT
python3 - <<'EOF_P'
import socket
s = socket.create_connection(('127.0.0.1', 8080)); s.sendall(b'GET /hello.txt HTTP/1.1\r\n\r\n'); print(s.recv(100).split(b'\r\n')[0])
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd subdirectory ACL denies [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
cat > www/dir/httpd.conf <<'EOF_CONF'
D:*
EOF_CONF
srv -h www
get /dir/data.txt
get /hello.txt | head -1
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd subdirectory config wipes the ACL on deeper paths [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
cat > h.conf <<'EOF_CONF'
D:*
EOF_CONF
srv -h www -c $PWD/h.conf
get /dir/data.txt | head -1
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd subdirectory mime config [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
cat > www/dir/httpd.conf <<'EOF_CONF'
.txt:text/x-dir
EOF_CONF
srv -h www
get /dir/data.txt | grep -i content-type
get /hello.txt | grep -i content-type
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd subdirectory index config [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
printf 'sub\n' > www/dir/other.htm
cat > www/dir/httpd.conf <<'EOF_CONF'
I:other.htm
EOF_CONF
srv -h www
get /dir/
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd auth: missing credentials [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
cat > h.conf <<'EOF_CONF'
/priv:alice:secret
EOF_CONF
srv -h www -c $PWD/h.conf
get /priv/secret.txt
get /hello.txt | head -1
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd auth: good credentials [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
cat > h.conf <<'EOF_CONF'
/priv:alice:secret
EOF_CONF
srv -h www -c $PWD/h.conf
get /priv/secret.txt 'Authorization: Basic YWxpY2U6c2VjcmV0\r\n'
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd auth: wrong password [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
cat > h.conf <<'EOF_CONF'
/priv:alice:secret
EOF_CONF
srv -h www -c $PWD/h.conf
get /priv/secret.txt 'Authorization: Basic YWxpY2U6d3Jvbmc=\r\n'
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd auth: wrong user [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
cat > h.conf <<'EOF_CONF'
/priv:alice:secret
EOF_CONF
srv -h www -c $PWD/h.conf
get /priv/secret.txt 'Authorization: Basic Ym9iOnNlY3JldA==\r\n'
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd auth: two users on one path [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
cat > h.conf <<'EOF_CONF'
/priv:alice:secret
/priv:bob:hunter2
EOF_CONF
srv -h www -c $PWD/h.conf
get /priv/secret.txt 'Authorization: Basic YWxpY2U6c2VjcmV0\r\n' | head -1
get /priv/secret.txt 'Authorization: Basic Ym9iOmh1bnRlcjI=\r\n' | head -1
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd auth: realm option [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
cat > h.conf <<'EOF_CONF'
/priv:alice:secret
EOF_CONF
srv -h www -c $PWD/h.conf -r 'My Realm'
get /priv/secret.txt | grep -i www-auth
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd auth: long realm is cut [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
cat > h.conf <<'EOF_CONF'
/priv:alice:secret
EOF_CONF
srv -h www -c $PWD/h.conf -r "$(python3 -c "print('r' * 1500)")"
get /priv/secret.txt | grep -i www-auth | wc -c
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd auth: prefix must end at a slash [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
mkdir www/privx; echo x > www/privx/f
cat > h.conf <<'EOF_CONF'
/priv:alice:secret
EOF_CONF
srv -h www -c $PWD/h.conf
get /privx/f | head -1
get /priv | head -1
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd auth: root path protects everything [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
cat > h.conf <<'EOF_CONF'
/:alice:secret
EOF_CONF
srv -h www -c $PWD/h.conf
get /hello.txt | head -1
get /hello.txt 'Authorization: Basic YWxpY2U6c2VjcmV0\r\n' | head -1
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd auth: longest prefix first [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
cat > h.conf <<'EOF_CONF'
/:root:rootpw
/priv:alice:secret
EOF_CONF
srv -h www -c $PWD/h.conf
get /priv/secret.txt 'Authorization: Basic YWxpY2U6c2VjcmV0\r\n' | head -1
get /priv/secret.txt 'Authorization: Basic cm9vdDpyb290cHc=\r\n' | head -1
get /hello.txt 'Authorization: Basic cm9vdDpyb290cHc=\r\n' | head -1
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd auth: md5 hashed password [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
cat > h.conf <<'EOF_CONF'
/priv:alice:$1$salt$cw5zl6a8B8CvGkAFgmpQP0
EOF_CONF
srv -h www -c $PWD/h.conf
get /priv/secret.txt 'Authorization: Basic YWxpY2U6c2VjcmV0\r\n' | head -1
get /priv/secret.txt 'Authorization: Basic YWxpY2U6bm9wZQ==\r\n' | head -1
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd auth: md5 hash from -m verifies [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
h=$(bb httpd -m pw1 | tr -d '\n')
echo "${h:0:3}"; echo ${#h}
printf '/priv:alice:%s\n' "$h" > h.conf
srv -h www -c $PWD/h.conf
get /priv/secret.txt 'Authorization: Basic YWxpY2U6cHcx\r\n' | head -1
get /priv/secret.txt 'Authorization: Basic YWxpY2U6cHcy\r\n' | head -1
stop; rm -f h.conf
EOF_INNER
unshare -rn bash t_inner.sh
## httpd -m output form [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
h=$(bb httpd -m secret)
echo "$h" | sed -E 's/^(\$1\$)[./0-9A-Za-z]{8}(\$)[./0-9A-Za-z]{22}$/\1SALT\2HASH/'
EOF_INNER
unshare -rn bash t_inner.sh
## httpd auth: sha512 hashed password [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
cat > h.conf <<'EOF_CONF'
/priv:alice:$6$saltsalt$qFmFH.bQmmtXzyBY0s9v7Oicd2z4XSIecDzlB5KiA2/jctKu9YterLp8wwnSq.qc.eoxqOmSuNp2xS0ktL3nh/
EOF_CONF
srv -h www -c $PWD/h.conf
get /priv/secret.txt 'Authorization: Basic YWxpY2U6SGVsbG8gd29ybGQh\r\n' | head -1
get /priv/secret.txt 'Authorization: Basic YWxpY2U6eA==\r\n' | head -1
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd auth: wildcard user with a passwd entry [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
cat > h.conf <<'EOF_CONF'
/priv:root:*
EOF_CONF
srv -h www -c $PWD/h.conf
get /priv/secret.txt 'Authorization: Basic cm9vdDp4\r\n' | head -1
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd auth: any user from passwd [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
cat > h.conf <<'EOF_CONF'
/priv:*:*
EOF_CONF
srv -h www -c $PWD/h.conf
get /priv/secret.txt 'Authorization: Basic bm9ib2R5Ong=\r\n' | head -1
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd auth: user with a colon in the password [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
cat > h.conf <<'EOF_CONF'
/priv:alice:se:cret
EOF_CONF
srv -h www -c $PWD/h.conf
get /priv/secret.txt 'Authorization: Basic YWxpY2U6c2U6Y3JldA==\r\n' | head -1
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd auth: credentials without a colon [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
cat > h.conf <<'EOF_CONF'
/priv:alice:secret
EOF_CONF
srv -h www -c $PWD/h.conf
get /priv/secret.txt 'Authorization: Basic YWxpY2VzZWNyZXQ=\r\n' | head -1
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd auth: not a Basic scheme [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
cat > h.conf <<'EOF_CONF'
/priv:alice:secret
EOF_CONF
srv -h www -c $PWD/h.conf
get /priv/secret.txt 'Authorization: Digest abc\r\n' | head -1
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd auth: case-insensitive header and scheme [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
cat > h.conf <<'EOF_CONF'
/priv:alice:secret
EOF_CONF
srv -h www -c $PWD/h.conf
get /priv/secret.txt 'authorization: basic YWxpY2U6c2VjcmV0\r\n' | head -1
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd auth: bad base64 [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
cat > h.conf <<'EOF_CONF'
/priv:alice:secret
EOF_CONF
srv -h www -c $PWD/h.conf
get /priv/secret.txt 'Authorization: Basic !!!!\r\n' | head -1
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd auth: file path under a protected directory with index [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
printf 'pidx\n' > www/priv/index.html
cat > h.conf <<'EOF_CONF'
/priv:alice:secret
EOF_CONF
srv -h www -c $PWD/h.conf
get /priv/ | head -1
get /priv/ 'Authorization: Basic YWxpY2U6c2VjcmV0\r\n' | tail -2
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd auth: subdirectory config adds its own rules [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
cat > www/priv/httpd.conf <<'EOF_CONF'
/secret.txt:bob:pw
EOF_CONF
srv -h www
get /priv/secret.txt | head -1
get /priv/secret.txt 'Authorization: Basic Ym9iOnB3\r\n' | head -1
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd auth: remote user reaches the CGI [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
cgi env.cgi '#!/bin/sh
printf "Content-type: text/plain\r\n\r\n"
env | grep -E "^(REMOTE_USER|AUTH_TYPE)="
'
cat > h.conf <<'EOF_CONF'
/cgi-bin:alice:secret
EOF_CONF
srv -h www -c $PWD/h.conf
get /cgi-bin/env.cgi 'Authorization: Basic YWxpY2U6c2VjcmV0\r\n'
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd CGI environment [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
cgi env.cgi '#!/bin/sh
printf '\''Content-type: text/plain\r\n\r\n'\''
env | grep -E '\''^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)'\'' | sed -E "s#(REMOTE_PORT=)[0-9]+#\\1N#; s#$PWD#PWD#g" | sort
'
srv -h $PWD/www
get /cgi-bin/env.cgi
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd CGI with a relative home [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
cgi env.cgi '#!/bin/sh
printf '\''Content-type: text/plain\r\n\r\n'\''
env | grep -E '\''^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)'\'' | sed -E "s#(REMOTE_PORT=)[0-9]+#\\1N#; s#$PWD#PWD#g" | sort
'
srv -h www
get /cgi-bin/env.cgi
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd CGI query string [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
cgi env.cgi '#!/bin/sh
printf '\''Content-type: text/plain\r\n\r\n'\''
env | grep -E '\''^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)'\'' | sed -E "s#(REMOTE_PORT=)[0-9]+#\\1N#; s#$PWD#PWD#g" | sort
'
srv -h www
get '/cgi-bin/env.cgi?a=1&b=%20x'
get '/cgi-bin/env.cgi?'
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd CGI path info [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
cgi env.cgi '#!/bin/sh
printf '\''Content-type: text/plain\r\n\r\n'\''
env | grep -E '\''^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)'\'' | sed -E "s#(REMOTE_PORT=)[0-9]+#\\1N#; s#$PWD#PWD#g" | sort
'
srv -h www
get /cgi-bin/env.cgi/extra/path
get '/cgi-bin/env.cgi/extra?q=1'
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd CGI request headers become variables [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
cgi env.cgi '#!/bin/sh
printf '\''Content-type: text/plain\r\n\r\n'\''
env | grep -E '\''^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)'\'' | sed -E "s#(REMOTE_PORT=)[0-9]+#\\1N#; s#$PWD#PWD#g" | sort
'
srv -h www
get /cgi-bin/env.cgi 'Host: example.com\r\nUser-Agent: test\r\nX-Custom-Header: v1\r\nContent-Type: text/x\r\nAccept: */*\r\nCookie: a=b\r\n'
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd CGI odd header names [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
cgi env.cgi '#!/bin/sh
printf '\''Content-type: text/plain\r\n\r\n'\''
env | grep -E '\''^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)'\'' | sed -E "s#(REMOTE_PORT=)[0-9]+#\\1N#; s#$PWD#PWD#g" | sort
'
srv -h www
get /cgi-bin/env.cgi 'a.b-c_d9: x\r\n1abc: y\r\nno-colon-line\r\n: empty\r\n'
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd CGI POST body [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
cgi post.cgi '#!/bin/sh
printf '\''Content-type: text/plain\r\n\r\n'\''
echo "len=$CONTENT_LENGTH method=$REQUEST_METHOD"
cat
'
srv -h www
req $PORT 'POST /cgi-bin/post.cgi HTTP/1.1\r\nContent-Length: 11\r\n\r\nhello world'
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd CGI POST with the body in a later packet [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
cgi post.cgi '#!/bin/sh
printf '\''Content-type: text/plain\r\n\r\n'\''
cat
'
srv -h www
req $PORT 'POST /cgi-bin/post.cgi HTTP/1.1\r\nContent-Length: 20\r\n\r\n01234567890123456789' 0.05
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd CGI POST without content length [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
cgi post.cgi '#!/bin/sh
printf '\''Content-type: text/plain\r\n\r\n'\''
echo "len=[$CONTENT_LENGTH]"
cat
'
srv -h www
req $PORT 'POST /cgi-bin/post.cgi HTTP/1.1\r\n\r\nabc'
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd CGI POST bad content length [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
cgi post.cgi '#!/bin/sh
printf '\''Content-type: text/plain\r\n\r\n'\''
cat
'
srv -h www
req $PORT 'POST /cgi-bin/post.cgi HTTP/1.1\r\nContent-Length: abc\r\n\r\n'
req $PORT 'POST /cgi-bin/post.cgi HTTP/1.1\r\nContent-Length: -1\r\n\r\n'
req $PORT 'POST /cgi-bin/post.cgi HTTP/1.1\r\nContent-Length:\r\n\r\n'
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd CGI big POST [timeout=40]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
cgi post.cgi '#!/bin/sh
printf '\''Content-type: text/plain\r\n\r\n'\''
wc -c
'
srv -h www
python3 - <<'EOF_P'
import socket
s = socket.create_connection(('127.0.0.1', 8080)); s.settimeout(8)
body = b'x' * 300000
s.sendall(b'POST /cgi-bin/post.cgi HTTP/1.1\r\nContent-Length: %d\r\n\r\n' % len(body) + body)
buf = b''
while True:
    d = s.recv(65536)
    if not d: break
    buf += d
print(buf.split(b'\r\n')[-1])
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd CGI Status header [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
cgi st.cgi '#!/bin/sh
printf '\''Status: 404 Not Here\r\nContent-type: text/plain\r\n\r\nbody\n'\''
'
srv -h www -v
get /cgi-bin/st.cgi
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd CGI Location header [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
cgi loc.cgi '#!/bin/sh
printf '\''Location: http://example.com/\r\n\r\n'\''
'
srv -h www -v
get /cgi-bin/loc.cgi
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd CGI that speaks HTTP itself [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
cgi nph.cgi '#!/bin/sh
printf '\''HTTP/1.1 418 Teapot\r\nContent-type: text/plain\r\n\r\ntea\n'\''
'
srv -h www
get /cgi-bin/nph.cgi
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd CGI without headers [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
cgi raw.cgi '#!/bin/sh
printf '\''just text\n'\''
'
srv -h www
get /cgi-bin/raw.cgi
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd CGI with a short output [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
cgi short.cgi '#!/bin/sh
printf '\''abc'\''
'
srv -h www
get /cgi-bin/short.cgi
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd CGI with no output [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
cgi none.cgi '#!/bin/sh
exit 0
'
srv -h www
get /cgi-bin/none.cgi
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd CGI with a long output [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
cgi long.cgi '#!/bin/sh
printf '\''Content-type: text/plain\r\n\r\n'\''
seq 1 50000
'
srv -h www
get /cgi-bin/long.cgi | md5sum
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd CGI that fails to run [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
printf 'not a script' > www/cgi-bin/bad.cgi; chmod 755 www/cgi-bin/bad.cgi
srv -h www
get /cgi-bin/bad.cgi
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd CGI that is not found [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
srv -h www
get /cgi-bin/nosuch.cgi
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd CGI file that is not executable is sent as a file [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
printf 'data file\n' > www/cgi-bin/plain.txt
srv -h www
get /cgi-bin/plain.txt
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd CGI directory is forbidden [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
srv -h www
get /cgi-bin/
get /cgi-bin
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd CGI in a subdirectory [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
mkdir -p www/cgi-bin/sub
cgi sub/in.cgi '#!/bin/sh
printf '\''Content-type: text/plain\r\n\r\npwd-end=%s\n'\'' "$(pwd | sed '\''s#.*/##'\'')"
'
srv -h www
get /cgi-bin/sub/in.cgi
get /cgi-bin/sub/in.cgi/pi
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd CGI HEAD [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
cgi env.cgi '#!/bin/sh
printf '\''Content-type: text/plain\r\n\r\n'\''
env | grep -E '\''^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)'\'' | sed -E "s#(REMOTE_PORT=)[0-9]+#\\1N#; s#$PWD#PWD#g" | sort
'
srv -h www
head /cgi-bin/env.cgi | head -3
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd CGI other methods [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
cgi m.cgi '#!/bin/sh
printf '\''Content-type: text/plain\r\n\r\n%s\n'\'' "$REQUEST_METHOD"
'
srv -h www
req $PORT 'PUT /cgi-bin/m.cgi HTTP/1.1\r\n\r\n'
req $PORT 'DELETE /cgi-bin/m.cgi HTTP/1.1\r\n\r\n'
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd CGI stdin closes when there is no body [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
cgi eof.cgi '#!/bin/sh
printf '\''Content-type: text/plain\r\n\r\n'\''
cat | wc -c
'
srv -h www
get /cgi-bin/eof.cgi
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd CGI stderr goes to the server [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
cgi err.cgi '#!/bin/sh
echo oops >&2
printf '\''Content-type: text/plain\r\n\r\nok\n'\''
'
srv -h www
get /cgi-bin/err.cgi
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd CGI index.cgi for directories without an index [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
cgi index.cgi '#!/bin/sh
printf '\''Content-type: text/plain\r\n\r\nindex q=%s uri=%s script=%s\n'\'' "$QUERY_STRING" "$REQUEST_URI" "$SCRIPT_NAME"
'
srv -h www
get /empty/?x=1
get /empty/
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd CGI interpreter from the config [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
printf 'echo "Content-type: text/plain"; echo; echo interp:$0\n' > www/run.sh
cat > h.conf <<'EOF_CONF'
*.sh:/bin/sh
EOF_CONF
srv -h www -c $PWD/h.conf
get /run.sh
get /run.sh/pi?q=1
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd CGI interpreter does not apply to other suffixes [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
printf 'echo hi\n' > www/run.sh
cat > h.conf <<'EOF_CONF'
*.sh:/bin/sh
EOF_CONF
srv -h www -c $PWD/h.conf
get /hello.txt
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd CGI interpreter with the first matching entry [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
printf 'echo "Content-type: text/plain"; echo; echo hi\n' > www/run.sh
cat > h.conf <<'EOF_CONF'
*.sh:/bin/nonexistent
*.sh:/bin/sh
EOF_CONF
srv -h www -c $PWD/h.conf
get /run.sh
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd CGI interpreter that is missing [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
printf 'echo hi\n' > www/run.sh
cat > h.conf <<'EOF_CONF'
*.sh:/nonexistent/interp
EOF_CONF
srv -h www -c $PWD/h.conf
get /run.sh | grep -a '^HTTP/1\|^Content-Length\|^echo'
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd CGI -K kills a stuck CGI [timeout=40]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
cgi stuck.cgi '#!/bin/sh
printf '\''Content-type: text/plain\r\n\r\npart'\''
sleep 30
'
srv -h www -K 2
get /cgi-bin/stuck.cgi
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd CGI -K kills a CGI that sent nothing [timeout=40]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
cgi stuck.cgi '#!/bin/sh
sleep 30
'
srv -h www -K 2
get /cgi-bin/stuck.cgi
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd CGI that exits before reading the body [timeout=40]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
cgi quick.cgi '#!/bin/sh
printf '\''Content-type: text/plain\r\n\r\nquick\n'\''
'
srv -h www
python3 - <<'EOF_P'
import socket
s = socket.create_connection(('127.0.0.1', 8080)); s.settimeout(8)
body = b'x' * 100000
s.sendall(b'POST /cgi-bin/quick.cgi HTTP/1.1\r\nContent-Length: %d\r\n\r\n' % len(body) + body)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'ERR'
print(buf.split(b'\r\n')[-1])
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd CGI too many headers [timeout=40]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
cgi env.cgi '#!/bin/sh
printf '\''Content-type: text/plain\r\n\r\n'\''
env | grep -E '\''^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)'\'' | sed -E "s#(REMOTE_PORT=)[0-9]+#\\1N#; s#$PWD#PWD#g" | sort
'
srv -h www
python3 - <<'EOF_P'
import socket
s = socket.create_connection(('127.0.0.1', 8080)); s.settimeout(8)
h = b''.join(b'X-H%d: ' % i + b'a' * 1000 + b'\r\n' for i in range(40))
s.sendall(b'GET /cgi-bin/env.cgi HTTP/1.1\r\n' + h + b'\r\n')
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: pass
print(buf[:80])
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd many headers without CGI are not limited [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
srv -h www
python3 - <<'EOF_P'
import socket
s = socket.create_connection(('127.0.0.1', 8080)); s.settimeout(8)
h = b''.join(b'X-H%d: ' % i + b'a' * 1000 + b'\r\n' for i in range(40))
s.sendall(b'GET /hello.txt HTTP/1.1\r\n' + h + b'\r\n')
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: pass
print(buf[:20])
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd proxy to another server [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
mkdir -p www2; echo backend > www2/b.txt
bb httpd -f -p 9090 -h www2 2>err2.txt & SP2=$!
waitlisten 9090
cat > h.conf <<'EOF_CONF'
P:/px:127.0.0.1:9090/
EOF_CONF
srv -h www -c $PWD/h.conf
get /px/b.txt
get /px/nosuch | head -1
get /hello.txt | head -1
stop; kill $SP2; wait $SP2 2>/dev/null; rm -f err2.txt
EOF_INNER
unshare -rn bash t_inner.sh
## httpd proxy with http:// prefix and a path [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
mkdir -p www2/inner; echo backend > www2/inner/b.txt
bb httpd -f -p 9090 -h www2 2>err2.txt & SP2=$!
waitlisten 9090
cat > h.conf <<'EOF_CONF'
P:/px:http://127.0.0.1:9090/inner
EOF_CONF
srv -h www -c $PWD/h.conf
get /px/b.txt
stop; kill $SP2; wait $SP2 2>/dev/null; rm -f err2.txt
EOF_INNER
unshare -rn bash t_inner.sh
## httpd proxy to a dead backend [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
cat > h.conf <<'EOF_CONF'
P:/px:127.0.0.1:9091/
EOF_CONF
srv -h www -c $PWD/h.conf
get /px/x
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd proxy POST [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
mkdir -p www2/cgi-bin; printf '#!/bin/sh\nprintf "Content-type: text/plain\\r\\n\\r\\n"\ncat\n' > www2/cgi-bin/e.cgi; chmod 755 www2/cgi-bin/e.cgi
bb httpd -f -p 9090 -h www2 2>err2.txt & SP2=$!
waitlisten 9090
cat > h.conf <<'EOF_CONF'
P:/px:127.0.0.1:9090/
EOF_CONF
srv -h www -c $PWD/h.conf
req $PORT 'POST /px/cgi-bin/e.cgi HTTP/1.1\r\nContent-Length: 5\r\n\r\nhello'
stop; kill $SP2; wait $SP2 2>/dev/null; rm -f err2.txt
EOF_INNER
unshare -rn bash t_inner.sh
## httpd proxy config errors [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
cat > h.conf <<'EOF_CONF'
P:/a
P:/b:
P:/c:host
P:/d:http://

EOF_CONF
srv -h www -c $PWD/h.conf
get /hello.txt | head -1
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd -d decodes [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
bb httpd -d 'Hello%20World%21+x'; echo; bb httpd -d '%41%4a%zz'; echo; bb httpd -d ''; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## httpd -e encodes [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
bb httpd -e '<Hello World>&"'; echo; bb httpd -e 'abc123'; echo; bb httpd -e ''; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## httpd -e with a high byte [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
bb httpd -e "$(printf 'a\303\251b')"; echo
EOF_INNER
unshare -rn bash t_inner.sh
## httpd no arguments is fine to parse but needs a port [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
cd www
bb httpd -f -p 99999 2>&1 | head -3; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## httpd -i serves one request on stdin [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
printf 'GET /hello.txt HTTP/1.0\r\n\r\n' | bb httpd -i -h www | sed -E 's/Date: .*/Date: D/'
EOF_INNER
unshare -rn bash t_inner.sh
## httpd -i GET index [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
printf 'GET / HTTP/1.0\r\n\r\n' | bb httpd -i -h www | sed -E 's/Date: .*/Date: D/'
EOF_INNER
unshare -rn bash t_inner.sh
## httpd -i a bad request [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
printf 'garbage\r\n\r\n' | bb httpd -i -h www | sed -E 's/Date: .*/Date: D/'
EOF_INNER
unshare -rn bash t_inner.sh
## httpd -i with CGI env of a pipe [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
cgi env.cgi '#!/bin/sh
printf '\''Content-type: text/plain\r\n\r\n'\''
env | grep -E '\''^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)'\'' | sed -E "s#(REMOTE_PORT=)[0-9]+#\\1N#; s#$PWD#PWD#g" | sort
'
printf 'GET /cgi-bin/env.cgi HTTP/1.0\r\n\r\n' | bb httpd -i -h www | sed -E 's/Date: .*/Date: D/'
EOF_INNER
unshare -rn bash t_inner.sh
## httpd -i verbose [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
printf 'GET /hello.txt HTTP/1.0\r\n\r\n' | bb httpd -i -v -h www 2>&1 >/dev/null | sed -E 's/^[^ ]*httpd/httpd/'
EOF_INNER
unshare -rn bash t_inner.sh
## httpd -i -vvv [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
printf 'GET /hello.txt HTTP/1.0\r\n\r\n' | bb httpd -i -vvv -h www 2>&1 >/dev/null
EOF_INNER
unshare -rn bash t_inner.sh
## httpd -h bad directory [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
bb httpd -f -p $PORT -h /nonexistent 2>&1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## httpd -p with an address [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
bb httpd -f -p 127.0.0.1:$PORT -h www 2>err.txt & SP=$!
waitlisten $PORT
get /hello.txt | head -1
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd -p bad port falls back to 80 [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
bb httpd -f -p 127.0.0.1 -h www 2>err.txt & SP=$!
waitlisten 80
get_p() { req 80 "GET /hello.txt HTTP/1.1\r\n\r\n"; }
get_p | head -1
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd -p port already in use [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
srv -h www
bb httpd -f -p $PORT -h www 2>&1; echo rc=$?
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd -v logs requests [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
srv -h www -v
get /hello.txt >/dev/null
get /nosuch >/dev/null
sleep 0.2
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd -vv logs more [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
srv -h www -vv
get /hello.txt >/dev/null
get /dir >/dev/null
sleep 0.2
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd -vvv logs connections [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
srv -h www -vvv
get /hello.txt >/dev/null
req $PORT '' >/dev/null
sleep 0.2
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd -vv logs a CGI [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
cgi env.cgi '#!/bin/sh
printf '\''Content-type: text/plain\r\n\r\n'\''
env | grep -E '\''^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)'\'' | sed -E "s#(REMOTE_PORT=)[0-9]+#\\1N#; s#$PWD#PWD#g" | sort
'
srv -h www -vv
get /cgi-bin/env.cgi > /dev/null
sleep 0.2
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd -vv logs proxying [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
mkdir -p www2; echo backend > www2/b.txt
bb httpd -f -p 9090 -h www2 2>err2.txt & SP2=$!
waitlisten 9090
cat > h.conf <<'EOF_CONF'
P:/px:127.0.0.1:9090/
EOF_CONF
srv -h www -c $PWD/h.conf -vv
get /px/b.txt >/dev/null
sleep 0.2
stop; kill $SP2; wait $SP2 2>/dev/null; rm -f err2.txt
EOF_INNER
unshare -rn bash t_inner.sh
## httpd -u drops privileges [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
bb httpd -f -p $PORT -h www -u 0 2>&1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## httpd -u unknown user [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
bb httpd -f -p $PORT -h www -u nosuchuser 2>&1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## httpd -u user:group [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
bb httpd -f -p $PORT -h www -u root:root 2>&1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## httpd -M bad [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
bb httpd -f -p $PORT -M x 2>&1 | head -3; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## httpd -K bad [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
bb httpd -f -p $PORT -K x 2>&1 | head -3; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## httpd -i with -f [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
printf 'GET /hello.txt HTTP/1.0\r\n\r\n' | bb httpd -i -f -h www | head -1
EOF_INNER
unshare -rn bash t_inner.sh
## httpd bad option [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
bb httpd -z 2>&1 | head -3; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## httpd daemonizes without -f [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
bb httpd -p $PORT -h www; echo rc=$?
waitlisten $PORT
get /hello.txt | head -1
pid=$(ss -ltnp | grep ':8080 ' | sed -E 's/.*pid=([0-9]+).*/\1/'); kill $pid; sleep 0.2; ss -ltn | grep -c ':8080 '
EOF_INNER
unshare -rn bash t_inner.sh
## httpd SIGHUP rereads the config [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
cat > h.conf <<'EOF_CONF'
.xyz:a/one
EOF_CONF
srv -h www -c $PWD/h.conf
get /file.xyz | grep -i content-type
cat > h.conf <<'EOF_CONF'
.xyz:a/two
EOF_CONF
kill -HUP $SP; sleep 0.5
get /file.xyz | grep -i content-type
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd SIGHUP with a deny rule [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
cat > h.conf <<'EOF_CONF'
A:*
EOF_CONF
srv -h www -c $PWD/h.conf
get /hello.txt | head -1
cat > h.conf <<'EOF_CONF'
D:*
EOF_CONF
kill -HUP $SP; sleep 0.5
get /hello.txt | head -1
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd SIGTERM stops the server [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
srv -h www
kill -TERM $SP; wait $SP; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## httpd header timeout [timeout=60]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
srv -h www
python3 - <<'EOF_P'
import socket, time
s = socket.create_connection(('127.0.0.1', 8080)); s.settimeout(40)
s.sendall(b'GET /hello.txt HTTP/1.1\r\n')
t = time.time()
buf = b''
while True:
    d = s.recv(65536)
    if not d: break
    buf += d
print(buf.split(b'\r\n')[0], 28 < time.time() - t < 33)
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd write timeout does not fire on a fast client [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
srv -h www
get /big.txt | wc -c
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd -M limits children and pauses [timeout=40]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
cgi slow.cgi '#!/bin/sh
sleep 1
printf '\''Content-type: text/plain\r\n\r\nok\n'\''
'
srv -h www -M 1
(get /cgi-bin/slow.cgi | tail -1) &
sleep 0.3
(get /cgi-bin/slow.cgi | tail -1) &
wait
stop | sed -E 's/children:[0-9]+/children:N/'
EOF_INNER
unshare -rn bash t_inner.sh
## httpd keeps working after a client resets [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
srv -h www
python3 - <<'EOF_P'
import socket, struct
s = socket.create_connection(('127.0.0.1', 8080))
s.setsockopt(socket.SOL_SOCKET, socket.SO_LINGER, struct.pack('ii', 1, 0))
s.sendall(b'GET /big.txt HTTP/1.1\r\n\r\n'); s.close()
EOF_P
sleep 0.3
get /hello.txt | head -1
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd verbose write errors [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
srv -h www -v
python3 - <<'EOF_P'
import socket, struct
s = socket.create_connection(('127.0.0.1', 8080))
s.setsockopt(socket.SOL_SOCKET, socket.SO_LINGER, struct.pack('ii', 1, 0))
s.sendall(b'GET /big.txt HTTP/1.1\r\n\r\n'); s.close()
EOF_P
sleep 0.5
get /hello.txt | head -1
stop | grep -v 'response:' | head -5
EOF_INNER
unshare -rn bash t_inner.sh
## httpd HUP rereads the config [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
cat > h.conf <<'EOF_CONF'
.xyz:a/first
EOF_CONF
srv -h www -c $PWD/h.conf
get /file.xyz | grep -i content-type
cat > h.conf <<'EOF_CONF'
.xyz:a/second
EOF_CONF
kill -HUP $SP; sleep 0.4
get /file.xyz | grep -i content-type
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd HUP twice and then serves [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
srv -h www
kill -HUP $SP; kill -HUP $SP; sleep 0.3
get /hello.txt | tail -1
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd HUP with the config gone [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
cat > h.conf <<'EOF_CONF'
.xyz:a/first
EOF_CONF
srv -h www -c $PWD/h.conf
rm h.conf; kill -HUP $SP; sleep 0.4
get /file.xyz | grep -i content-type
get /hello.txt | tail -1
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd HUP during a request [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
cgi slow.cgi '#!/bin/sh
sleep 1
printf '\''Content-type: text/plain\r\n\r\nok\n'\''
'
srv -h www
(get /cgi-bin/slow.cgi | tail -1) &
sleep 0.4; kill -HUP $SP; wait %2 2>/dev/null; sleep 0.2
get /hello.txt | tail -1
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd TERM while idle [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
ulimit -c 0
site
srv -h www
get /hello.txt | tail -1
kill -TERM $SP; wait $SP 2>/dev/null; echo rc=$?; en < err.txt; left
EOF_INNER
unshare -rn bash t_inner.sh
## httpd INT while idle [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
ulimit -c 0
site
srv -h www
get /hello.txt | tail -1
kill -INT $SP; wait $SP 2>/dev/null; echo rc=$?; en < err.txt; left
EOF_INNER
unshare -rn bash t_inner.sh
## httpd QUIT while idle [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
ulimit -c 0
site
srv -h www
get /hello.txt | tail -1
kill -QUIT $SP; wait $SP 2>/dev/null; echo rc=$?; en < err.txt; left
EOF_INNER
unshare -rn bash t_inner.sh
## httpd USR1 while idle [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
ulimit -c 0
site
srv -h www
get /hello.txt | tail -1
kill -USR1 $SP; wait $SP 2>/dev/null; echo rc=$?; en < err.txt; left
EOF_INNER
unshare -rn bash t_inner.sh
## httpd USR2 while idle [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
ulimit -c 0
site
srv -h www
get /hello.txt | tail -1
kill -USR2 $SP; wait $SP 2>/dev/null; echo rc=$?; en < err.txt; left
EOF_INNER
unshare -rn bash t_inner.sh
## httpd ALRM while idle [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
ulimit -c 0
site
srv -h www
get /hello.txt | tail -1
kill -ALRM $SP; wait $SP 2>/dev/null; echo rc=$?; en < err.txt; left
EOF_INNER
unshare -rn bash t_inner.sh
## httpd TERM while a request is running leaves the request [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
ulimit -c 0
site
cgi slow.cgi '#!/bin/sh
sleep 1
printf '\''Content-type: text/plain\r\n\r\nok\n'\''
'
srv -h www
(get /cgi-bin/slow.cgi | tail -1) &
sleep 0.4; kill -TERM $SP; wait $SP 2>/dev/null; echo rc=$?; wait %2; sleep 0.3
left
EOF_INNER
unshare -rn bash t_inner.sh
## httpd CGI children are reaped [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
cgi q.cgi '#!/bin/sh
printf '\''Content-type: text/plain\r\n\r\nok\n'\''
'
srv -h www
for i in 1 2 3; do get /cgi-bin/q.cgi | tail -1; done
sleep 0.3
ps --ppid $SP -o stat= | grep -c Z
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd -K kills a stuck CGI [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
ulimit -c 0
site
cgi stuck.cgi '#!/bin/sh
printf '\''Content-type: text/plain\r\n\r\npart\n'\''
sleep 30
'
srv -h www -K 1
get /cgi-bin/stuck.cgi | tail -2
sleep 2.5
left
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd -K kills a CGI that sent nothing [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
ulimit -c 0
site
cgi stuck.cgi '#!/bin/sh
sleep 30
'
srv -h www -K 1
get /cgi-bin/stuck.cgi | head -1
sleep 2.5
left
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd -K kills a CGI that ignores TERM [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
ulimit -c 0
site
cgi stuck.cgi '#!/bin/sh
trap '\'''\'' TERM
sleep 30
'
srv -h www -K 1
get /cgi-bin/stuck.cgi | head -1
sleep 3
left
stop
EOF_INNER
unshare -rn bash t_inner.sh
## httpd CGI sees default SIGPIPE and SIGCHLD [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
PORT=8080
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
req() { python3 - "$@" <<'EOF_P'
import socket, sys, re, time
port = int(sys.argv[1]); data = sys.argv[2].encode().decode('unicode_escape').encode('latin1')
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0
s = socket.create_connection(('127.0.0.1', port)); s.settimeout(8)
if delay:
    for i in range(0, len(data), 7): s.sendall(data[i:i+7]); time.sleep(delay)
else:
    s.sendall(data)
buf = b''
try:
    while True:
        d = s.recv(65536)
        if not d: break
        buf += d
except Exception as e: buf += b'<<%s>>' % type(e).__name__.encode()
text = buf.decode('latin1')
text = re.sub(r'Date: [^\r]*', 'Date: D', text)
sys.stdout.write(text.replace('\r', '\\r'))
sys.stdout.write('\n')
EOF_P
}
get() { req $PORT "GET $1 HTTP/1.1\r\n$2\r\n"; }
head() { req $PORT "HEAD $1 HTTP/1.1\r\n$2\r\n"; }
en() { sed -E 's#[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]{4,5}#IP:PORT#g; s#:[0-9]{4,5}\b#:PORT#g; s#cgi:[0-9]+#cgi:N#g'; }
srv() { bb httpd -f -p $PORT "$@" 2>err.txt & SP=$!; waitlisten $PORT; }
stop() { kill $SP 2>/dev/null; wait $SP 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
site() {
  mkdir -p www/dir www/cgi-bin www/sub www/priv www/empty
  printf 'hello\n' > www/hello.txt
  printf '<html>home</html>\n' > www/index.html
  printf '<html>dir</html>\n' > www/dir/index.html
  printf 'data\n' > www/dir/data.txt
  seq 1 3000 > www/big.txt
  printf 'body{}\n' > www/style.css
  printf 'x=1;\n' > www/app.js
  printf 'PNG\n' > www/pic.png
  printf 'unknown\n' > www/file.xyz
  printf 'noext\n' > www/noext
  printf 'secret\n' > www/priv/secret.txt
  printf 'sp ace\n' > 'www/sp ace.txt'
  printf 'c\n' > www/a.c
  printf 'h\n' > www/a.h
  printf 'cc\n' > www/a.cc
  printf 'cpp\n' > www/a.cpp
  printf 'htm\n' > www/a.htm
  printf 'jpg\n' > www/a.jpg
  printf 'jpeg\n' > www/a.jpeg
  printf 'gif\n' > www/a.gif
  printf 'svg\n' > www/a.svg
  printf 'wav\n' > www/a.wav
  printf 'avi\n' > www/a.avi
  printf 'mov\n' > www/a.mov
  printf 'qt\n' > www/a.qt
  printf 'mpe\n' > www/a.mpe
  printf 'mpeg\n' > www/a.mpeg
  printf 'mid\n' > www/a.mid
  printf 'midi\n' > www/a.midi
  printf 'mp3\n' > www/a.mp3
  printf 'av\n' > www/a.av
  printf 'cp\n' > www/a.cp
  printf 'hh\n' > www/a.hh
  find www -exec touch -d '2020-01-02 03:04:05 UTC' {} +
}
cgi() { printf '%s' "$2" > www/cgi-bin/$1; chmod 755 www/cgi-bin/$1; touch -d '2020-01-02 03:04:05 UTC' www/cgi-bin/$1; }
ENVF="env | grep -E '^(REQUEST_|SCRIPT_|QUERY_|PATH_INFO|CONTENT_|REMOTE_|SERVER_|GATEWAY|HTTP_|AUTH_)' | sed -E 's#(REMOTE_PORT=)[0-9]+#\\\\1N#; s#$PWD#PWD#g' | sort"
site
cgi sig.cgi '#!/bin/sh
printf '\''Content-type: text/plain\r\n\r\n'\''
grep -E '\''^Sig(Ign|Blk)'\'' /proc/$$/status
'
srv -h www
get /cgi-bin/sig.cgi | tail -2
stop
EOF_INNER
unshare -rn bash t_inner.sh
