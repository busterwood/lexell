## inetd echo stream [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/:[0-9]{4,5}\b/:PORT/g; s/[0-9]+ ?: ?exit/N: exit/'; }
conf() { cat > inetd.conf; }
srv() { bb inetd -f -e "$@" 2>err.txt & SP=$!; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
tcp() { local port=$1; shift; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; [ -n "$1" ] && printf "$1" >&3; timeout ${2:-1} cat <&3; exec 3<&-; }
tcp1() { local port=$1; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; printf "$2" >&3; read -t 3 -r l <&3; printf '%s\n' "$l"; exec 3<&-; }
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(float(sys.argv[3]) if len(sys.argv) > 3 else 2)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode().decode('unicode_escape').encode('latin1'))
try:
    d = s.recv(1000)
    print(repr(d) if len(d) < 20 and not d.isascii() else d.decode('latin1').replace('\r', '\\r').replace('\n', '\\n'))
except Exception as e: print('no reply')
EOF_P
}
dayt() { sed -E 's/^[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9]{2} [0-9:]{8} [0-9]{4}/DAYTIME/'; }
conf <<'E'
127.0.0.1:echo stream tcp nowait root internal
E
srv inetd.conf
waitlisten 7
tcp 7 'hello\nworld\n'
stop
EOF_INNER
unshare -rn bash t_inner.sh
## inetd echo stream large [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/:[0-9]{4,5}\b/:PORT/g; s/[0-9]+ ?: ?exit/N: exit/'; }
conf() { cat > inetd.conf; }
srv() { bb inetd -f -e "$@" 2>err.txt & SP=$!; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
tcp() { local port=$1; shift; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; [ -n "$1" ] && printf "$1" >&3; timeout ${2:-1} cat <&3; exec 3<&-; }
tcp1() { local port=$1; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; printf "$2" >&3; read -t 3 -r l <&3; printf '%s\n' "$l"; exec 3<&-; }
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(float(sys.argv[3]) if len(sys.argv) > 3 else 2)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode().decode('unicode_escape').encode('latin1'))
try:
    d = s.recv(1000)
    print(repr(d) if len(d) < 20 and not d.isascii() else d.decode('latin1').replace('\r', '\\r').replace('\n', '\\n'))
except Exception as e: print('no reply')
EOF_P
}
dayt() { sed -E 's/^[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9]{2} [0-9:]{8} [0-9]{4}/DAYTIME/'; }
conf <<'E'
127.0.0.1:echo stream tcp nowait root internal
E
srv inetd.conf
waitlisten 7
python3 -c "import sys; sys.stdout.write('x' * 300000)" > in.txt
exec 3<>/dev/tcp/127.0.0.1/7; (cat in.txt >&3; ) & timeout 5 head -c 300000 <&3 | md5sum; md5sum < in.txt; exec 3<&-
stop
EOF_INNER
unshare -rn bash t_inner.sh
## inetd discard stream [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/:[0-9]{4,5}\b/:PORT/g; s/[0-9]+ ?: ?exit/N: exit/'; }
conf() { cat > inetd.conf; }
srv() { bb inetd -f -e "$@" 2>err.txt & SP=$!; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
tcp() { local port=$1; shift; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; [ -n "$1" ] && printf "$1" >&3; timeout ${2:-1} cat <&3; exec 3<&-; }
tcp1() { local port=$1; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; printf "$2" >&3; read -t 3 -r l <&3; printf '%s\n' "$l"; exec 3<&-; }
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(float(sys.argv[3]) if len(sys.argv) > 3 else 2)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode().decode('unicode_escape').encode('latin1'))
try:
    d = s.recv(1000)
    print(repr(d) if len(d) < 20 and not d.isascii() else d.decode('latin1').replace('\r', '\\r').replace('\n', '\\n'))
except Exception as e: print('no reply')
EOF_P
}
dayt() { sed -E 's/^[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9]{2} [0-9:]{8} [0-9]{4}/DAYTIME/'; }
conf <<'E'
127.0.0.1:discard stream tcp nowait root internal
E
srv inetd.conf
waitlisten 9
tcp 9 'hello\n' 1; echo rc=$?
stop
EOF_INNER
unshare -rn bash t_inner.sh
## inetd daytime stream [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/:[0-9]{4,5}\b/:PORT/g; s/[0-9]+ ?: ?exit/N: exit/'; }
conf() { cat > inetd.conf; }
srv() { bb inetd -f -e "$@" 2>err.txt & SP=$!; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
tcp() { local port=$1; shift; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; [ -n "$1" ] && printf "$1" >&3; timeout ${2:-1} cat <&3; exec 3<&-; }
tcp1() { local port=$1; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; printf "$2" >&3; read -t 3 -r l <&3; printf '%s\n' "$l"; exec 3<&-; }
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(float(sys.argv[3]) if len(sys.argv) > 3 else 2)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode().decode('unicode_escape').encode('latin1'))
try:
    d = s.recv(1000)
    print(repr(d) if len(d) < 20 and not d.isascii() else d.decode('latin1').replace('\r', '\\r').replace('\n', '\\n'))
except Exception as e: print('no reply')
EOF_P
}
dayt() { sed -E 's/^[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9]{2} [0-9:]{8} [0-9]{4}/DAYTIME/'; }
conf <<'E'
127.0.0.1:daytime stream tcp nowait root internal
E
srv inetd.conf
waitlisten 13
tcp 13 | dayt | od -c | head
stop
EOF_INNER
unshare -rn bash t_inner.sh
## inetd time stream [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/:[0-9]{4,5}\b/:PORT/g; s/[0-9]+ ?: ?exit/N: exit/'; }
conf() { cat > inetd.conf; }
srv() { bb inetd -f -e "$@" 2>err.txt & SP=$!; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
tcp() { local port=$1; shift; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; [ -n "$1" ] && printf "$1" >&3; timeout ${2:-1} cat <&3; exec 3<&-; }
tcp1() { local port=$1; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; printf "$2" >&3; read -t 3 -r l <&3; printf '%s\n' "$l"; exec 3<&-; }
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(float(sys.argv[3]) if len(sys.argv) > 3 else 2)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode().decode('unicode_escape').encode('latin1'))
try:
    d = s.recv(1000)
    print(repr(d) if len(d) < 20 and not d.isascii() else d.decode('latin1').replace('\r', '\\r').replace('\n', '\\n'))
except Exception as e: print('no reply')
EOF_P
}
dayt() { sed -E 's/^[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9]{2} [0-9:]{8} [0-9]{4}/DAYTIME/'; }
conf <<'E'
127.0.0.1:time stream tcp nowait root internal
E
srv inetd.conf
waitlisten 37
tcp 37 '' 1 > t.bin; wc -c < t.bin; python3 -c "import struct,time; v=struct.unpack('>I', open('t.bin','rb').read())[0]; print(abs(v - 2208988800 - time.time()) < 5)"
stop
EOF_INNER
unshare -rn bash t_inner.sh
## inetd chargen stream [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/:[0-9]{4,5}\b/:PORT/g; s/[0-9]+ ?: ?exit/N: exit/'; }
conf() { cat > inetd.conf; }
srv() { bb inetd -f -e "$@" 2>err.txt & SP=$!; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
tcp() { local port=$1; shift; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; [ -n "$1" ] && printf "$1" >&3; timeout ${2:-1} cat <&3; exec 3<&-; }
tcp1() { local port=$1; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; printf "$2" >&3; read -t 3 -r l <&3; printf '%s\n' "$l"; exec 3<&-; }
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(float(sys.argv[3]) if len(sys.argv) > 3 else 2)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode().decode('unicode_escape').encode('latin1'))
try:
    d = s.recv(1000)
    print(repr(d) if len(d) < 20 and not d.isascii() else d.decode('latin1').replace('\r', '\\r').replace('\n', '\\n'))
except Exception as e: print('no reply')
EOF_P
}
dayt() { sed -E 's/^[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9]{2} [0-9:]{8} [0-9]{4}/DAYTIME/'; }
conf <<'E'
127.0.0.1:chargen stream tcp nowait root internal
E
srv inetd.conf
waitlisten 19
exec 3<>/dev/tcp/127.0.0.1/19; head -c 740 <&3 | od -c | head -30; exec 3<&-
stop
EOF_INNER
unshare -rn bash t_inner.sh
## inetd chargen stream wraps around [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/:[0-9]{4,5}\b/:PORT/g; s/[0-9]+ ?: ?exit/N: exit/'; }
conf() { cat > inetd.conf; }
srv() { bb inetd -f -e "$@" 2>err.txt & SP=$!; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
tcp() { local port=$1; shift; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; [ -n "$1" ] && printf "$1" >&3; timeout ${2:-1} cat <&3; exec 3<&-; }
tcp1() { local port=$1; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; printf "$2" >&3; read -t 3 -r l <&3; printf '%s\n' "$l"; exec 3<&-; }
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(float(sys.argv[3]) if len(sys.argv) > 3 else 2)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode().decode('unicode_escape').encode('latin1'))
try:
    d = s.recv(1000)
    print(repr(d) if len(d) < 20 and not d.isascii() else d.decode('latin1').replace('\r', '\\r').replace('\n', '\\n'))
except Exception as e: print('no reply')
EOF_P
}
dayt() { sed -E 's/^[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9]{2} [0-9:]{8} [0-9]{4}/DAYTIME/'; }
conf <<'E'
127.0.0.1:chargen stream tcp nowait root internal
E
srv inetd.conf
waitlisten 19
exec 3<>/dev/tcp/127.0.0.1/19; head -c 7400 <&3 | tail -c 200 | od -c | head; exec 3<&-
stop
EOF_INNER
unshare -rn bash t_inner.sh
## inetd echo dgram [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/:[0-9]{4,5}\b/:PORT/g; s/[0-9]+ ?: ?exit/N: exit/'; }
conf() { cat > inetd.conf; }
srv() { bb inetd -f -e "$@" 2>err.txt & SP=$!; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
tcp() { local port=$1; shift; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; [ -n "$1" ] && printf "$1" >&3; timeout ${2:-1} cat <&3; exec 3<&-; }
tcp1() { local port=$1; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; printf "$2" >&3; read -t 3 -r l <&3; printf '%s\n' "$l"; exec 3<&-; }
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(float(sys.argv[3]) if len(sys.argv) > 3 else 2)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode().decode('unicode_escape').encode('latin1'))
try:
    d = s.recv(1000)
    print(repr(d) if len(d) < 20 and not d.isascii() else d.decode('latin1').replace('\r', '\\r').replace('\n', '\\n'))
except Exception as e: print('no reply')
EOF_P
}
dayt() { sed -E 's/^[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9]{2} [0-9:]{8} [0-9]{4}/DAYTIME/'; }
conf <<'E'
127.0.0.1:echo dgram udp wait root internal
E
srv inetd.conf
waitudp 7
udp 7 'ping\n'
udp 7 'again\n'
stop
EOF_INNER
unshare -rn bash t_inner.sh
## inetd discard dgram [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/:[0-9]{4,5}\b/:PORT/g; s/[0-9]+ ?: ?exit/N: exit/'; }
conf() { cat > inetd.conf; }
srv() { bb inetd -f -e "$@" 2>err.txt & SP=$!; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
tcp() { local port=$1; shift; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; [ -n "$1" ] && printf "$1" >&3; timeout ${2:-1} cat <&3; exec 3<&-; }
tcp1() { local port=$1; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; printf "$2" >&3; read -t 3 -r l <&3; printf '%s\n' "$l"; exec 3<&-; }
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(float(sys.argv[3]) if len(sys.argv) > 3 else 2)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode().decode('unicode_escape').encode('latin1'))
try:
    d = s.recv(1000)
    print(repr(d) if len(d) < 20 and not d.isascii() else d.decode('latin1').replace('\r', '\\r').replace('\n', '\\n'))
except Exception as e: print('no reply')
EOF_P
}
dayt() { sed -E 's/^[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9]{2} [0-9:]{8} [0-9]{4}/DAYTIME/'; }
conf <<'E'
127.0.0.1:discard dgram udp wait root internal
E
srv inetd.conf
waitudp 9
udp 9 'ping' 1
stop
EOF_INNER
unshare -rn bash t_inner.sh
## inetd daytime dgram [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/:[0-9]{4,5}\b/:PORT/g; s/[0-9]+ ?: ?exit/N: exit/'; }
conf() { cat > inetd.conf; }
srv() { bb inetd -f -e "$@" 2>err.txt & SP=$!; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
tcp() { local port=$1; shift; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; [ -n "$1" ] && printf "$1" >&3; timeout ${2:-1} cat <&3; exec 3<&-; }
tcp1() { local port=$1; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; printf "$2" >&3; read -t 3 -r l <&3; printf '%s\n' "$l"; exec 3<&-; }
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(float(sys.argv[3]) if len(sys.argv) > 3 else 2)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode().decode('unicode_escape').encode('latin1'))
try:
    d = s.recv(1000)
    print(repr(d) if len(d) < 20 and not d.isascii() else d.decode('latin1').replace('\r', '\\r').replace('\n', '\\n'))
except Exception as e: print('no reply')
EOF_P
}
dayt() { sed -E 's/^[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9]{2} [0-9:]{8} [0-9]{4}/DAYTIME/'; }
conf <<'E'
127.0.0.1:daytime dgram udp wait root internal
E
srv inetd.conf
waitudp 13
udp 13 'x' | dayt
stop
EOF_INNER
unshare -rn bash t_inner.sh
## inetd time dgram [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/:[0-9]{4,5}\b/:PORT/g; s/[0-9]+ ?: ?exit/N: exit/'; }
conf() { cat > inetd.conf; }
srv() { bb inetd -f -e "$@" 2>err.txt & SP=$!; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
tcp() { local port=$1; shift; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; [ -n "$1" ] && printf "$1" >&3; timeout ${2:-1} cat <&3; exec 3<&-; }
tcp1() { local port=$1; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; printf "$2" >&3; read -t 3 -r l <&3; printf '%s\n' "$l"; exec 3<&-; }
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(float(sys.argv[3]) if len(sys.argv) > 3 else 2)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode().decode('unicode_escape').encode('latin1'))
try:
    d = s.recv(1000)
    print(repr(d) if len(d) < 20 and not d.isascii() else d.decode('latin1').replace('\r', '\\r').replace('\n', '\\n'))
except Exception as e: print('no reply')
EOF_P
}
dayt() { sed -E 's/^[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9]{2} [0-9:]{8} [0-9]{4}/DAYTIME/'; }
conf <<'E'
127.0.0.1:time dgram udp wait root internal
E
srv inetd.conf
waitudp 37
udp 37 'x' | wc -c
stop
EOF_INNER
unshare -rn bash t_inner.sh
## inetd chargen dgram [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/:[0-9]{4,5}\b/:PORT/g; s/[0-9]+ ?: ?exit/N: exit/'; }
conf() { cat > inetd.conf; }
srv() { bb inetd -f -e "$@" 2>err.txt & SP=$!; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
tcp() { local port=$1; shift; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; [ -n "$1" ] && printf "$1" >&3; timeout ${2:-1} cat <&3; exec 3<&-; }
tcp1() { local port=$1; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; printf "$2" >&3; read -t 3 -r l <&3; printf '%s\n' "$l"; exec 3<&-; }
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(float(sys.argv[3]) if len(sys.argv) > 3 else 2)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode().decode('unicode_escape').encode('latin1'))
try:
    d = s.recv(1000)
    print(repr(d) if len(d) < 20 and not d.isascii() else d.decode('latin1').replace('\r', '\\r').replace('\n', '\\n'))
except Exception as e: print('no reply')
EOF_P
}
dayt() { sed -E 's/^[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9]{2} [0-9:]{8} [0-9]{4}/DAYTIME/'; }
conf <<'E'
127.0.0.1:chargen dgram udp wait root internal
E
srv inetd.conf
waitudp 19
udp 19 'x'
udp 19 'x'
udp 19 'x'
stop
EOF_INNER
unshare -rn bash t_inner.sh
## inetd all built-in services at once [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/:[0-9]{4,5}\b/:PORT/g; s/[0-9]+ ?: ?exit/N: exit/'; }
conf() { cat > inetd.conf; }
srv() { bb inetd -f -e "$@" 2>err.txt & SP=$!; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
tcp() { local port=$1; shift; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; [ -n "$1" ] && printf "$1" >&3; timeout ${2:-1} cat <&3; exec 3<&-; }
tcp1() { local port=$1; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; printf "$2" >&3; read -t 3 -r l <&3; printf '%s\n' "$l"; exec 3<&-; }
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(float(sys.argv[3]) if len(sys.argv) > 3 else 2)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode().decode('unicode_escape').encode('latin1'))
try:
    d = s.recv(1000)
    print(repr(d) if len(d) < 20 and not d.isascii() else d.decode('latin1').replace('\r', '\\r').replace('\n', '\\n'))
except Exception as e: print('no reply')
EOF_P
}
dayt() { sed -E 's/^[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9]{2} [0-9:]{8} [0-9]{4}/DAYTIME/'; }
conf <<'E'
127.0.0.1:echo stream tcp nowait root internal
127.0.0.1:discard stream tcp nowait root internal
127.0.0.1:daytime stream tcp nowait root internal
127.0.0.1:time stream tcp nowait root internal
127.0.0.1:chargen stream tcp nowait root internal
127.0.0.1:echo dgram udp wait root internal
E
srv inetd.conf
waitlisten 19
waitudp 7
tcp 7 'a\n'
udp 7 'b\n'
tcp 13 | dayt
stop
EOF_INNER
unshare -rn bash t_inner.sh
## inetd many echo connections [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/:[0-9]{4,5}\b/:PORT/g; s/[0-9]+ ?: ?exit/N: exit/'; }
conf() { cat > inetd.conf; }
srv() { bb inetd -f -e "$@" 2>err.txt & SP=$!; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
tcp() { local port=$1; shift; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; [ -n "$1" ] && printf "$1" >&3; timeout ${2:-1} cat <&3; exec 3<&-; }
tcp1() { local port=$1; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; printf "$2" >&3; read -t 3 -r l <&3; printf '%s\n' "$l"; exec 3<&-; }
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(float(sys.argv[3]) if len(sys.argv) > 3 else 2)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode().decode('unicode_escape').encode('latin1'))
try:
    d = s.recv(1000)
    print(repr(d) if len(d) < 20 and not d.isascii() else d.decode('latin1').replace('\r', '\\r').replace('\n', '\\n'))
except Exception as e: print('no reply')
EOF_P
}
dayt() { sed -E 's/^[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9]{2} [0-9:]{8} [0-9]{4}/DAYTIME/'; }
conf <<'E'
127.0.0.1:echo stream tcp nowait root internal
E
srv inetd.conf
waitlisten 7
for i in 1 2 3 4 5 6; do tcp 7 "msg$i\n"; done
stop
EOF_INNER
unshare -rn bash t_inner.sh
## inetd echo parallel clients [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/:[0-9]{4,5}\b/:PORT/g; s/[0-9]+ ?: ?exit/N: exit/'; }
conf() { cat > inetd.conf; }
srv() { bb inetd -f -e "$@" 2>err.txt & SP=$!; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
tcp() { local port=$1; shift; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; [ -n "$1" ] && printf "$1" >&3; timeout ${2:-1} cat <&3; exec 3<&-; }
tcp1() { local port=$1; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; printf "$2" >&3; read -t 3 -r l <&3; printf '%s\n' "$l"; exec 3<&-; }
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(float(sys.argv[3]) if len(sys.argv) > 3 else 2)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode().decode('unicode_escape').encode('latin1'))
try:
    d = s.recv(1000)
    print(repr(d) if len(d) < 20 and not d.isascii() else d.decode('latin1').replace('\r', '\\r').replace('\n', '\\n'))
except Exception as e: print('no reply')
EOF_P
}
dayt() { sed -E 's/^[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9]{2} [0-9:]{8} [0-9]{4}/DAYTIME/'; }
conf <<'E'
127.0.0.1:echo stream tcp nowait root internal
E
srv inetd.conf
waitlisten 7
for i in 1 2 3; do (tcp 7 "msg$i\n" > o$i.txt) & done
wait %2 %3 %4
cat o1.txt o2.txt o3.txt
stop
EOF_INNER
unshare -rn bash t_inner.sh
## inetd nowait service runs a program [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/:[0-9]{4,5}\b/:PORT/g; s/[0-9]+ ?: ?exit/N: exit/'; }
conf() { cat > inetd.conf; }
srv() { bb inetd -f -e "$@" 2>err.txt & SP=$!; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
tcp() { local port=$1; shift; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; [ -n "$1" ] && printf "$1" >&3; timeout ${2:-1} cat <&3; exec 3<&-; }
tcp1() { local port=$1; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; printf "$2" >&3; read -t 3 -r l <&3; printf '%s\n' "$l"; exec 3<&-; }
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(float(sys.argv[3]) if len(sys.argv) > 3 else 2)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode().decode('unicode_escape').encode('latin1'))
try:
    d = s.recv(1000)
    print(repr(d) if len(d) < 20 and not d.isascii() else d.decode('latin1').replace('\r', '\\r').replace('\n', '\\n'))
except Exception as e: print('no reply')
EOF_P
}
dayt() { sed -E 's/^[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9]{2} [0-9:]{8} [0-9]{4}/DAYTIME/'; }
conf <<'E'
127.0.0.1:5000 stream tcp nowait root /bin/echo echo hello world
E
srv inetd.conf
waitlisten 5000
tcp 5000
stop
EOF_INNER
unshare -rn bash t_inner.sh
## inetd program gets the socket as stdin and stdout [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/:[0-9]{4,5}\b/:PORT/g; s/[0-9]+ ?: ?exit/N: exit/'; }
conf() { cat > inetd.conf; }
srv() { bb inetd -f -e "$@" 2>err.txt & SP=$!; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
tcp() { local port=$1; shift; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; [ -n "$1" ] && printf "$1" >&3; timeout ${2:-1} cat <&3; exec 3<&-; }
tcp1() { local port=$1; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; printf "$2" >&3; read -t 3 -r l <&3; printf '%s\n' "$l"; exec 3<&-; }
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(float(sys.argv[3]) if len(sys.argv) > 3 else 2)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode().decode('unicode_escape').encode('latin1'))
try:
    d = s.recv(1000)
    print(repr(d) if len(d) < 20 and not d.isascii() else d.decode('latin1').replace('\r', '\\r').replace('\n', '\\n'))
except Exception as e: print('no reply')
EOF_P
}
dayt() { sed -E 's/^[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9]{2} [0-9:]{8} [0-9]{4}/DAYTIME/'; }
conf <<'E'
127.0.0.1:5000 stream tcp nowait root /bin/cat cat
E
srv inetd.conf
waitlisten 5000
tcp 5000 'via cat\n'
stop
EOF_INNER
unshare -rn bash t_inner.sh
## inetd program stderr goes to the socket for nowait [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/:[0-9]{4,5}\b/:PORT/g; s/[0-9]+ ?: ?exit/N: exit/'; }
conf() { cat > inetd.conf; }
srv() { bb inetd -f -e "$@" 2>err.txt & SP=$!; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
tcp() { local port=$1; shift; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; [ -n "$1" ] && printf "$1" >&3; timeout ${2:-1} cat <&3; exec 3<&-; }
tcp1() { local port=$1; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; printf "$2" >&3; read -t 3 -r l <&3; printf '%s\n' "$l"; exec 3<&-; }
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(float(sys.argv[3]) if len(sys.argv) > 3 else 2)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode().decode('unicode_escape').encode('latin1'))
try:
    d = s.recv(1000)
    print(repr(d) if len(d) < 20 and not d.isascii() else d.decode('latin1').replace('\r', '\\r').replace('\n', '\\n'))
except Exception as e: print('no reply')
EOF_P
}
dayt() { sed -E 's/^[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9]{2} [0-9:]{8} [0-9]{4}/DAYTIME/'; }
conf <<'E'
127.0.0.1:5000 stream tcp nowait root /bin/ls ls /nonexistent-dir
E
srv inetd.conf
waitlisten 5000
tcp 5000
stop
EOF_INNER
unshare -rn bash t_inner.sh
## inetd nowait program with arguments [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/:[0-9]{4,5}\b/:PORT/g; s/[0-9]+ ?: ?exit/N: exit/'; }
conf() { cat > inetd.conf; }
srv() { bb inetd -f -e "$@" 2>err.txt & SP=$!; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
tcp() { local port=$1; shift; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; [ -n "$1" ] && printf "$1" >&3; timeout ${2:-1} cat <&3; exec 3<&-; }
tcp1() { local port=$1; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; printf "$2" >&3; read -t 3 -r l <&3; printf '%s\n' "$l"; exec 3<&-; }
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(float(sys.argv[3]) if len(sys.argv) > 3 else 2)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode().decode('unicode_escape').encode('latin1'))
try:
    d = s.recv(1000)
    print(repr(d) if len(d) < 20 and not d.isascii() else d.decode('latin1').replace('\r', '\\r').replace('\n', '\\n'))
except Exception as e: print('no reply')
EOF_P
}
dayt() { sed -E 's/^[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9]{2} [0-9:]{8} [0-9]{4}/DAYTIME/'; }
printf 'echo "$0 $1 $2"\n' > svc.sh
conf <<'E'
127.0.0.1:5000 stream tcp nowait root /bin/sh sh svc.sh a b
E
srv inetd.conf
waitlisten 5000
tcp 5000
stop
EOF_INNER
unshare -rn bash t_inner.sh
## inetd service without arguments uses the program as argv0 [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/:[0-9]{4,5}\b/:PORT/g; s/[0-9]+ ?: ?exit/N: exit/'; }
conf() { cat > inetd.conf; }
srv() { bb inetd -f -e "$@" 2>err.txt & SP=$!; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
tcp() { local port=$1; shift; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; [ -n "$1" ] && printf "$1" >&3; timeout ${2:-1} cat <&3; exec 3<&-; }
tcp1() { local port=$1; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; printf "$2" >&3; read -t 3 -r l <&3; printf '%s\n' "$l"; exec 3<&-; }
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(float(sys.argv[3]) if len(sys.argv) > 3 else 2)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode().decode('unicode_escape').encode('latin1'))
try:
    d = s.recv(1000)
    print(repr(d) if len(d) < 20 and not d.isascii() else d.decode('latin1').replace('\r', '\\r').replace('\n', '\\n'))
except Exception as e: print('no reply')
EOF_P
}
dayt() { sed -E 's/^[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9]{2} [0-9:]{8} [0-9]{4}/DAYTIME/'; }
conf <<'E'
127.0.0.1:5000 stream tcp nowait root /bin/sh
E
srv inetd.conf
waitlisten 5000
tcp 5000 'echo $0\nexit\n'
stop
EOF_INNER
unshare -rn bash t_inner.sh
## inetd program found via PATH [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/:[0-9]{4,5}\b/:PORT/g; s/[0-9]+ ?: ?exit/N: exit/'; }
conf() { cat > inetd.conf; }
srv() { bb inetd -f -e "$@" 2>err.txt & SP=$!; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
tcp() { local port=$1; shift; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; [ -n "$1" ] && printf "$1" >&3; timeout ${2:-1} cat <&3; exec 3<&-; }
tcp1() { local port=$1; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; printf "$2" >&3; read -t 3 -r l <&3; printf '%s\n' "$l"; exec 3<&-; }
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(float(sys.argv[3]) if len(sys.argv) > 3 else 2)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode().decode('unicode_escape').encode('latin1'))
try:
    d = s.recv(1000)
    print(repr(d) if len(d) < 20 and not d.isascii() else d.decode('latin1').replace('\r', '\\r').replace('\n', '\\n'))
except Exception as e: print('no reply')
EOF_P
}
dayt() { sed -E 's/^[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9]{2} [0-9:]{8} [0-9]{4}/DAYTIME/'; }
conf <<'E'
127.0.0.1:5000 stream tcp nowait root echo echo path
E
srv inetd.conf
waitlisten 5000
tcp 5000
stop
EOF_INNER
unshare -rn bash t_inner.sh
## inetd program that does not exist [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/:[0-9]{4,5}\b/:PORT/g; s/[0-9]+ ?: ?exit/N: exit/'; }
conf() { cat > inetd.conf; }
srv() { bb inetd -f -e "$@" 2>err.txt & SP=$!; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
tcp() { local port=$1; shift; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; [ -n "$1" ] && printf "$1" >&3; timeout ${2:-1} cat <&3; exec 3<&-; }
tcp1() { local port=$1; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; printf "$2" >&3; read -t 3 -r l <&3; printf '%s\n' "$l"; exec 3<&-; }
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(float(sys.argv[3]) if len(sys.argv) > 3 else 2)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode().decode('unicode_escape').encode('latin1'))
try:
    d = s.recv(1000)
    print(repr(d) if len(d) < 20 and not d.isascii() else d.decode('latin1').replace('\r', '\\r').replace('\n', '\\n'))
except Exception as e: print('no reply')
EOF_P
}
dayt() { sed -E 's/^[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9]{2} [0-9:]{8} [0-9]{4}/DAYTIME/'; }
conf <<'E'
127.0.0.1:5000 stream tcp nowait root /nonexistent/prog prog
E
srv inetd.conf
waitlisten 5000
tcp 5000
stop
EOF_INNER
unshare -rn bash t_inner.sh
## inetd program is a new session [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/:[0-9]{4,5}\b/:PORT/g; s/[0-9]+ ?: ?exit/N: exit/'; }
conf() { cat > inetd.conf; }
srv() { bb inetd -f -e "$@" 2>err.txt & SP=$!; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
tcp() { local port=$1; shift; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; [ -n "$1" ] && printf "$1" >&3; timeout ${2:-1} cat <&3; exec 3<&-; }
tcp1() { local port=$1; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; printf "$2" >&3; read -t 3 -r l <&3; printf '%s\n' "$l"; exec 3<&-; }
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(float(sys.argv[3]) if len(sys.argv) > 3 else 2)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode().decode('unicode_escape').encode('latin1'))
try:
    d = s.recv(1000)
    print(repr(d) if len(d) < 20 and not d.isascii() else d.decode('latin1').replace('\r', '\\r').replace('\n', '\\n'))
except Exception as e: print('no reply')
EOF_P
}
dayt() { sed -E 's/^[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9]{2} [0-9:]{8} [0-9]{4}/DAYTIME/'; }
printf 'import os\nprint(os.getsid(0) == os.getpid())\n' > svc.py
conf <<'E'
127.0.0.1:5000 stream tcp nowait root /usr/bin/python3 python3 svc.py
E
srv inetd.conf
waitlisten 5000
tcp 5000
stop
EOF_INNER
unshare -rn bash t_inner.sh
## inetd program closes the listening socket [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/:[0-9]{4,5}\b/:PORT/g; s/[0-9]+ ?: ?exit/N: exit/'; }
conf() { cat > inetd.conf; }
srv() { bb inetd -f -e "$@" 2>err.txt & SP=$!; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
tcp() { local port=$1; shift; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; [ -n "$1" ] && printf "$1" >&3; timeout ${2:-1} cat <&3; exec 3<&-; }
tcp1() { local port=$1; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; printf "$2" >&3; read -t 3 -r l <&3; printf '%s\n' "$l"; exec 3<&-; }
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(float(sys.argv[3]) if len(sys.argv) > 3 else 2)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode().decode('unicode_escape').encode('latin1'))
try:
    d = s.recv(1000)
    print(repr(d) if len(d) < 20 and not d.isascii() else d.decode('latin1').replace('\r', '\\r').replace('\n', '\\n'))
except Exception as e: print('no reply')
EOF_P
}
dayt() { sed -E 's/^[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9]{2} [0-9:]{8} [0-9]{4}/DAYTIME/'; }
printf 'import os\nprint(sorted(os.listdir(\"/proc/self/fd\"))[:5])\n' > svc.py
conf <<'E'
127.0.0.1:5000 stream tcp nowait root /usr/bin/python3 python3 svc.py
127.0.0.1:5001 stream tcp nowait root /bin/echo echo x
E
srv inetd.conf
waitlisten 5001
tcp 5000
stop
EOF_INNER
unshare -rn bash t_inner.sh
## inetd runs the program as another user [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/:[0-9]{4,5}\b/:PORT/g; s/[0-9]+ ?: ?exit/N: exit/'; }
conf() { cat > inetd.conf; }
srv() { bb inetd -f -e "$@" 2>err.txt & SP=$!; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
tcp() { local port=$1; shift; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; [ -n "$1" ] && printf "$1" >&3; timeout ${2:-1} cat <&3; exec 3<&-; }
tcp1() { local port=$1; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; printf "$2" >&3; read -t 3 -r l <&3; printf '%s\n' "$l"; exec 3<&-; }
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(float(sys.argv[3]) if len(sys.argv) > 3 else 2)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode().decode('unicode_escape').encode('latin1'))
try:
    d = s.recv(1000)
    print(repr(d) if len(d) < 20 and not d.isascii() else d.decode('latin1').replace('\r', '\\r').replace('\n', '\\n'))
except Exception as e: print('no reply')
EOF_P
}
dayt() { sed -E 's/^[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9]{2} [0-9:]{8} [0-9]{4}/DAYTIME/'; }
conf <<'E'
127.0.0.1:5000 stream tcp nowait nobody /usr/bin/id id -u
E
srv inetd.conf
waitlisten 5000
tcp 5000
stop
EOF_INNER
unshare -rn bash t_inner.sh
## inetd user.group [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/:[0-9]{4,5}\b/:PORT/g; s/[0-9]+ ?: ?exit/N: exit/'; }
conf() { cat > inetd.conf; }
srv() { bb inetd -f -e "$@" 2>err.txt & SP=$!; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
tcp() { local port=$1; shift; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; [ -n "$1" ] && printf "$1" >&3; timeout ${2:-1} cat <&3; exec 3<&-; }
tcp1() { local port=$1; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; printf "$2" >&3; read -t 3 -r l <&3; printf '%s\n' "$l"; exec 3<&-; }
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(float(sys.argv[3]) if len(sys.argv) > 3 else 2)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode().decode('unicode_escape').encode('latin1'))
try:
    d = s.recv(1000)
    print(repr(d) if len(d) < 20 and not d.isascii() else d.decode('latin1').replace('\r', '\\r').replace('\n', '\\n'))
except Exception as e: print('no reply')
EOF_P
}
dayt() { sed -E 's/^[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9]{2} [0-9:]{8} [0-9]{4}/DAYTIME/'; }
conf <<'E'
127.0.0.1:5000 stream tcp nowait root.root /usr/bin/id id -g
E
srv inetd.conf
waitlisten 5000
tcp 5000
stop
EOF_INNER
unshare -rn bash t_inner.sh
## inetd user:group [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/:[0-9]{4,5}\b/:PORT/g; s/[0-9]+ ?: ?exit/N: exit/'; }
conf() { cat > inetd.conf; }
srv() { bb inetd -f -e "$@" 2>err.txt & SP=$!; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
tcp() { local port=$1; shift; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; [ -n "$1" ] && printf "$1" >&3; timeout ${2:-1} cat <&3; exec 3<&-; }
tcp1() { local port=$1; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; printf "$2" >&3; read -t 3 -r l <&3; printf '%s\n' "$l"; exec 3<&-; }
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(float(sys.argv[3]) if len(sys.argv) > 3 else 2)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode().decode('unicode_escape').encode('latin1'))
try:
    d = s.recv(1000)
    print(repr(d) if len(d) < 20 and not d.isascii() else d.decode('latin1').replace('\r', '\\r').replace('\n', '\\n'))
except Exception as e: print('no reply')
EOF_P
}
dayt() { sed -E 's/^[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9]{2} [0-9:]{8} [0-9]{4}/DAYTIME/'; }
conf <<'E'
127.0.0.1:5000 stream tcp nowait root:root /usr/bin/id id -g
E
srv inetd.conf
waitlisten 5000
tcp 5000
stop
EOF_INNER
unshare -rn bash t_inner.sh
## inetd root with another group [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/:[0-9]{4,5}\b/:PORT/g; s/[0-9]+ ?: ?exit/N: exit/'; }
conf() { cat > inetd.conf; }
srv() { bb inetd -f -e "$@" 2>err.txt & SP=$!; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
tcp() { local port=$1; shift; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; [ -n "$1" ] && printf "$1" >&3; timeout ${2:-1} cat <&3; exec 3<&-; }
tcp1() { local port=$1; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; printf "$2" >&3; read -t 3 -r l <&3; printf '%s\n' "$l"; exec 3<&-; }
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(float(sys.argv[3]) if len(sys.argv) > 3 else 2)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode().decode('unicode_escape').encode('latin1'))
try:
    d = s.recv(1000)
    print(repr(d) if len(d) < 20 and not d.isascii() else d.decode('latin1').replace('\r', '\\r').replace('\n', '\\n'))
except Exception as e: print('no reply')
EOF_P
}
dayt() { sed -E 's/^[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9]{2} [0-9:]{8} [0-9]{4}/DAYTIME/'; }
conf <<'E'
127.0.0.1:5000 stream tcp nowait root:nobody /usr/bin/id id -g
E
srv inetd.conf
waitlisten 5000
tcp 5000
stop
EOF_INNER
unshare -rn bash t_inner.sh
## inetd unknown user [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/:[0-9]{4,5}\b/:PORT/g; s/[0-9]+ ?: ?exit/N: exit/'; }
conf() { cat > inetd.conf; }
srv() { bb inetd -f -e "$@" 2>err.txt & SP=$!; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
tcp() { local port=$1; shift; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; [ -n "$1" ] && printf "$1" >&3; timeout ${2:-1} cat <&3; exec 3<&-; }
tcp1() { local port=$1; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; printf "$2" >&3; read -t 3 -r l <&3; printf '%s\n' "$l"; exec 3<&-; }
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(float(sys.argv[3]) if len(sys.argv) > 3 else 2)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode().decode('unicode_escape').encode('latin1'))
try:
    d = s.recv(1000)
    print(repr(d) if len(d) < 20 and not d.isascii() else d.decode('latin1').replace('\r', '\\r').replace('\n', '\\n'))
except Exception as e: print('no reply')
EOF_P
}
dayt() { sed -E 's/^[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9]{2} [0-9:]{8} [0-9]{4}/DAYTIME/'; }
conf <<'E'
127.0.0.1:5000 stream tcp nowait nosuchuser /bin/echo echo hi
E
srv inetd.conf
waitlisten 5000
tcp 5000
stop
EOF_INNER
unshare -rn bash t_inner.sh
## inetd unknown group [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/:[0-9]{4,5}\b/:PORT/g; s/[0-9]+ ?: ?exit/N: exit/'; }
conf() { cat > inetd.conf; }
srv() { bb inetd -f -e "$@" 2>err.txt & SP=$!; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
tcp() { local port=$1; shift; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; [ -n "$1" ] && printf "$1" >&3; timeout ${2:-1} cat <&3; exec 3<&-; }
tcp1() { local port=$1; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; printf "$2" >&3; read -t 3 -r l <&3; printf '%s\n' "$l"; exec 3<&-; }
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(float(sys.argv[3]) if len(sys.argv) > 3 else 2)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode().decode('unicode_escape').encode('latin1'))
try:
    d = s.recv(1000)
    print(repr(d) if len(d) < 20 and not d.isascii() else d.decode('latin1').replace('\r', '\\r').replace('\n', '\\n'))
except Exception as e: print('no reply')
EOF_P
}
dayt() { sed -E 's/^[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9]{2} [0-9:]{8} [0-9]{4}/DAYTIME/'; }
conf <<'E'
127.0.0.1:5000 stream tcp nowait root:nosuchgroup /bin/echo echo hi
E
srv inetd.conf
waitlisten 5000
tcp 5000
stop
EOF_INNER
unshare -rn bash t_inner.sh
## inetd wait udp service gets the datagram [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/:[0-9]{4,5}\b/:PORT/g; s/[0-9]+ ?: ?exit/N: exit/'; }
conf() { cat > inetd.conf; }
srv() { bb inetd -f -e "$@" 2>err.txt & SP=$!; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
tcp() { local port=$1; shift; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; [ -n "$1" ] && printf "$1" >&3; timeout ${2:-1} cat <&3; exec 3<&-; }
tcp1() { local port=$1; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; printf "$2" >&3; read -t 3 -r l <&3; printf '%s\n' "$l"; exec 3<&-; }
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(float(sys.argv[3]) if len(sys.argv) > 3 else 2)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode().decode('unicode_escape').encode('latin1'))
try:
    d = s.recv(1000)
    print(repr(d) if len(d) < 20 and not d.isascii() else d.decode('latin1').replace('\r', '\\r').replace('\n', '\\n'))
except Exception as e: print('no reply')
EOF_P
}
dayt() { sed -E 's/^[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9]{2} [0-9:]{8} [0-9]{4}/DAYTIME/'; }
cat > svc.py <<'E'
import socket, sys
s = socket.fromfd(0, socket.AF_INET, socket.SOCK_DGRAM)
d, a = s.recvfrom(100)
s.sendto(b'got ' + d, a)
E
conf <<'E'
127.0.0.1:5000 dgram udp wait root /usr/bin/python3 python3 svc.py
E
srv inetd.conf
waitudp 5000
udp 5000 hello
sleep 0.3
udp 5000 again
stop
EOF_INNER
unshare -rn bash t_inner.sh
## inetd wait udp service exit status is reported [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/:[0-9]{4,5}\b/:PORT/g; s/[0-9]+ ?: ?exit/N: exit/'; }
conf() { cat > inetd.conf; }
srv() { bb inetd -f -e "$@" 2>err.txt & SP=$!; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
tcp() { local port=$1; shift; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; [ -n "$1" ] && printf "$1" >&3; timeout ${2:-1} cat <&3; exec 3<&-; }
tcp1() { local port=$1; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; printf "$2" >&3; read -t 3 -r l <&3; printf '%s\n' "$l"; exec 3<&-; }
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(float(sys.argv[3]) if len(sys.argv) > 3 else 2)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode().decode('unicode_escape').encode('latin1'))
try:
    d = s.recv(1000)
    print(repr(d) if len(d) < 20 and not d.isascii() else d.decode('latin1').replace('\r', '\\r').replace('\n', '\\n'))
except Exception as e: print('no reply')
EOF_P
}
dayt() { sed -E 's/^[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9]{2} [0-9:]{8} [0-9]{4}/DAYTIME/'; }
cat > svc.py <<'E'
import socket, sys
s = socket.fromfd(0, socket.AF_INET, socket.SOCK_DGRAM)
d, a = s.recvfrom(100)
sys.exit(3)
E
conf <<'E'
127.0.0.1:5000 dgram udp wait root /usr/bin/python3 python3 svc.py
E
srv inetd.conf
waitudp 5000
udp 5000 hello 1
sleep 0.5
stop
EOF_INNER
unshare -rn bash t_inner.sh
## inetd wait udp service killed by a signal is reported [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/:[0-9]{4,5}\b/:PORT/g; s/[0-9]+ ?: ?exit/N: exit/'; }
conf() { cat > inetd.conf; }
srv() { bb inetd -f -e "$@" 2>err.txt & SP=$!; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
tcp() { local port=$1; shift; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; [ -n "$1" ] && printf "$1" >&3; timeout ${2:-1} cat <&3; exec 3<&-; }
tcp1() { local port=$1; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; printf "$2" >&3; read -t 3 -r l <&3; printf '%s\n' "$l"; exec 3<&-; }
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(float(sys.argv[3]) if len(sys.argv) > 3 else 2)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode().decode('unicode_escape').encode('latin1'))
try:
    d = s.recv(1000)
    print(repr(d) if len(d) < 20 and not d.isascii() else d.decode('latin1').replace('\r', '\\r').replace('\n', '\\n'))
except Exception as e: print('no reply')
EOF_P
}
dayt() { sed -E 's/^[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9]{2} [0-9:]{8} [0-9]{4}/DAYTIME/'; }
cat > svc.py <<'E'
import os, signal
os.kill(os.getpid(), signal.SIGKILL)
E
conf <<'E'
127.0.0.1:5000 dgram udp wait root /usr/bin/python3 python3 svc.py
E
srv inetd.conf
waitudp 5000
udp 5000 hello 1
sleep 0.5
kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt | sort -u; rm -f err.txt
EOF_INNER
unshare -rn bash t_inner.sh
## inetd wait service is not served while the child runs [timeout=30]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/:[0-9]{4,5}\b/:PORT/g; s/[0-9]+ ?: ?exit/N: exit/'; }
conf() { cat > inetd.conf; }
srv() { bb inetd -f -e "$@" 2>err.txt & SP=$!; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
tcp() { local port=$1; shift; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; [ -n "$1" ] && printf "$1" >&3; timeout ${2:-1} cat <&3; exec 3<&-; }
tcp1() { local port=$1; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; printf "$2" >&3; read -t 3 -r l <&3; printf '%s\n' "$l"; exec 3<&-; }
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(float(sys.argv[3]) if len(sys.argv) > 3 else 2)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode().decode('unicode_escape').encode('latin1'))
try:
    d = s.recv(1000)
    print(repr(d) if len(d) < 20 and not d.isascii() else d.decode('latin1').replace('\r', '\\r').replace('\n', '\\n'))
except Exception as e: print('no reply')
EOF_P
}
dayt() { sed -E 's/^[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9]{2} [0-9:]{8} [0-9]{4}/DAYTIME/'; }
cat > svc.py <<'E'
import socket, sys, time
s = socket.fromfd(0, socket.AF_INET, socket.SOCK_DGRAM)
d, a = s.recvfrom(100)
time.sleep(1)
s.sendto(b'got ' + d, a)
E
conf <<'E'
127.0.0.1:5000 dgram udp wait root /usr/bin/python3 python3 svc.py
E
srv inetd.conf
waitudp 5000
udp 5000 first 5 &
sleep 0.3
udp 5000 second 5
wait %2
stop
EOF_INNER
unshare -rn bash t_inner.sh
## inetd nowait udp service [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/:[0-9]{4,5}\b/:PORT/g; s/[0-9]+ ?: ?exit/N: exit/'; }
conf() { cat > inetd.conf; }
srv() { bb inetd -f -e "$@" 2>err.txt & SP=$!; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
tcp() { local port=$1; shift; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; [ -n "$1" ] && printf "$1" >&3; timeout ${2:-1} cat <&3; exec 3<&-; }
tcp1() { local port=$1; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; printf "$2" >&3; read -t 3 -r l <&3; printf '%s\n' "$l"; exec 3<&-; }
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(float(sys.argv[3]) if len(sys.argv) > 3 else 2)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode().decode('unicode_escape').encode('latin1'))
try:
    d = s.recv(1000)
    print(repr(d) if len(d) < 20 and not d.isascii() else d.decode('latin1').replace('\r', '\\r').replace('\n', '\\n'))
except Exception as e: print('no reply')
EOF_P
}
dayt() { sed -E 's/^[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9]{2} [0-9:]{8} [0-9]{4}/DAYTIME/'; }
cat > svc.py <<'E'
import socket, sys
s = socket.fromfd(0, socket.AF_INET, socket.SOCK_DGRAM)
d = s.recv(100)
s.send(b'got ' + d)
E
conf <<'E'
127.0.0.1:5000 dgram udp nowait root /usr/bin/python3 python3 svc.py
E
srv inetd.conf
waitudp 5000
udp 5000 hello
udp 5000 again
stop
EOF_INNER
unshare -rn bash t_inner.sh
## inetd wait tcp service gets the listening socket [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/:[0-9]{4,5}\b/:PORT/g; s/[0-9]+ ?: ?exit/N: exit/'; }
conf() { cat > inetd.conf; }
srv() { bb inetd -f -e "$@" 2>err.txt & SP=$!; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
tcp() { local port=$1; shift; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; [ -n "$1" ] && printf "$1" >&3; timeout ${2:-1} cat <&3; exec 3<&-; }
tcp1() { local port=$1; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; printf "$2" >&3; read -t 3 -r l <&3; printf '%s\n' "$l"; exec 3<&-; }
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(float(sys.argv[3]) if len(sys.argv) > 3 else 2)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode().decode('unicode_escape').encode('latin1'))
try:
    d = s.recv(1000)
    print(repr(d) if len(d) < 20 and not d.isascii() else d.decode('latin1').replace('\r', '\\r').replace('\n', '\\n'))
except Exception as e: print('no reply')
EOF_P
}
dayt() { sed -E 's/^[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9]{2} [0-9:]{8} [0-9]{4}/DAYTIME/'; }
cat > svc.py <<'E'
import socket
s = socket.fromfd(0, socket.AF_INET, socket.SOCK_STREAM)
c, a = s.accept()
c.send(b'accepted\n')
c.close()
E
conf <<'E'
127.0.0.1:5000 stream tcp wait root /usr/bin/python3 python3 svc.py
E
srv inetd.conf
waitlisten 5000
tcp 5000
sleep 0.5
tcp 5000
stop
EOF_INNER
unshare -rn bash t_inner.sh
## inetd tcp6 service [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/:[0-9]{4,5}\b/:PORT/g; s/[0-9]+ ?: ?exit/N: exit/'; }
conf() { cat > inetd.conf; }
srv() { bb inetd -f -e "$@" 2>err.txt & SP=$!; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
tcp() { local port=$1; shift; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; [ -n "$1" ] && printf "$1" >&3; timeout ${2:-1} cat <&3; exec 3<&-; }
tcp1() { local port=$1; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; printf "$2" >&3; read -t 3 -r l <&3; printf '%s\n' "$l"; exec 3<&-; }
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(float(sys.argv[3]) if len(sys.argv) > 3 else 2)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode().decode('unicode_escape').encode('latin1'))
try:
    d = s.recv(1000)
    print(repr(d) if len(d) < 20 and not d.isascii() else d.decode('latin1').replace('\r', '\\r').replace('\n', '\\n'))
except Exception as e: print('no reply')
EOF_P
}
dayt() { sed -E 's/^[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9]{2} [0-9:]{8} [0-9]{4}/DAYTIME/'; }
conf <<'E'
::1:5000 stream tcp6 nowait root /bin/echo echo six
E
srv inetd.conf
for i in $(seq 100); do ss -ltn | grep -q '\]:5000' && break; sleep 0.05; done
exec 3<>/dev/tcp/::1/5000; cat <&3; exec 3<&-
stop
EOF_INNER
unshare -rn bash t_inner.sh
## inetd udp6 service [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/:[0-9]{4,5}\b/:PORT/g; s/[0-9]+ ?: ?exit/N: exit/'; }
conf() { cat > inetd.conf; }
srv() { bb inetd -f -e "$@" 2>err.txt & SP=$!; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
tcp() { local port=$1; shift; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; [ -n "$1" ] && printf "$1" >&3; timeout ${2:-1} cat <&3; exec 3<&-; }
tcp1() { local port=$1; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; printf "$2" >&3; read -t 3 -r l <&3; printf '%s\n' "$l"; exec 3<&-; }
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(float(sys.argv[3]) if len(sys.argv) > 3 else 2)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode().decode('unicode_escape').encode('latin1'))
try:
    d = s.recv(1000)
    print(repr(d) if len(d) < 20 and not d.isascii() else d.decode('latin1').replace('\r', '\\r').replace('\n', '\\n'))
except Exception as e: print('no reply')
EOF_P
}
dayt() { sed -E 's/^[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9]{2} [0-9:]{8} [0-9]{4}/DAYTIME/'; }
conf <<'E'
::1:echo dgram udp6 wait root internal
E
srv inetd.conf
for i in $(seq 100); do ss -lun | grep -q '\]:7' && break; sleep 0.05; done
python3 - <<'EOF_P'
import socket
s = socket.socket(socket.AF_INET6, socket.SOCK_DGRAM); s.settimeout(2)
s.sendto(b'six', ('::1', 7)); print(s.recv(10))
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## inetd wildcard host [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/:[0-9]{4,5}\b/:PORT/g; s/[0-9]+ ?: ?exit/N: exit/'; }
conf() { cat > inetd.conf; }
srv() { bb inetd -f -e "$@" 2>err.txt & SP=$!; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
tcp() { local port=$1; shift; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; [ -n "$1" ] && printf "$1" >&3; timeout ${2:-1} cat <&3; exec 3<&-; }
tcp1() { local port=$1; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; printf "$2" >&3; read -t 3 -r l <&3; printf '%s\n' "$l"; exec 3<&-; }
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(float(sys.argv[3]) if len(sys.argv) > 3 else 2)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode().decode('unicode_escape').encode('latin1'))
try:
    d = s.recv(1000)
    print(repr(d) if len(d) < 20 and not d.isascii() else d.decode('latin1').replace('\r', '\\r').replace('\n', '\\n'))
except Exception as e: print('no reply')
EOF_P
}
dayt() { sed -E 's/^[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9]{2} [0-9:]{8} [0-9]{4}/DAYTIME/'; }
conf <<'E'
*:echo stream tcp nowait root internal
E
srv inetd.conf
waitlisten 7
tcp 7 'any\n'
stop
EOF_INNER
unshare -rn bash t_inner.sh
## inetd default host line [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/:[0-9]{4,5}\b/:PORT/g; s/[0-9]+ ?: ?exit/N: exit/'; }
conf() { cat > inetd.conf; }
srv() { bb inetd -f -e "$@" 2>err.txt & SP=$!; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
tcp() { local port=$1; shift; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; [ -n "$1" ] && printf "$1" >&3; timeout ${2:-1} cat <&3; exec 3<&-; }
tcp1() { local port=$1; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; printf "$2" >&3; read -t 3 -r l <&3; printf '%s\n' "$l"; exec 3<&-; }
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(float(sys.argv[3]) if len(sys.argv) > 3 else 2)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode().decode('unicode_escape').encode('latin1'))
try:
    d = s.recv(1000)
    print(repr(d) if len(d) < 20 and not d.isascii() else d.decode('latin1').replace('\r', '\\r').replace('\n', '\\n'))
except Exception as e: print('no reply')
EOF_P
}
dayt() { sed -E 's/^[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9]{2} [0-9:]{8} [0-9]{4}/DAYTIME/'; }
conf <<'E'
127.0.0.1:
echo stream tcp nowait root internal
discard stream tcp nowait root internal
*:
daytime stream tcp nowait root internal
E
srv inetd.conf
waitlisten 13
ss -ltn | grep -E ':(7|9|13) ' | awk '{print $4}' | sort -t: -k2 -n
stop
EOF_INNER
unshare -rn bash t_inner.sh
## inetd host list creates one entry per host [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/:[0-9]{4,5}\b/:PORT/g; s/[0-9]+ ?: ?exit/N: exit/'; }
conf() { cat > inetd.conf; }
srv() { bb inetd -f -e "$@" 2>err.txt & SP=$!; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
tcp() { local port=$1; shift; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; [ -n "$1" ] && printf "$1" >&3; timeout ${2:-1} cat <&3; exec 3<&-; }
tcp1() { local port=$1; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; printf "$2" >&3; read -t 3 -r l <&3; printf '%s\n' "$l"; exec 3<&-; }
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(float(sys.argv[3]) if len(sys.argv) > 3 else 2)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode().decode('unicode_escape').encode('latin1'))
try:
    d = s.recv(1000)
    print(repr(d) if len(d) < 20 and not d.isascii() else d.decode('latin1').replace('\r', '\\r').replace('\n', '\\n'))
except Exception as e: print('no reply')
EOF_P
}
dayt() { sed -E 's/^[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9]{2} [0-9:]{8} [0-9]{4}/DAYTIME/'; }
conf <<'E'
127.0.0.1,127.0.0.2:echo stream tcp nowait root internal
E
srv inetd.conf
waitlisten 7
ss -ltn | grep ':7 ' | awk '{print $4}' | sort
stop
EOF_INNER
unshare -rn bash t_inner.sh
## inetd numeric service [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/:[0-9]{4,5}\b/:PORT/g; s/[0-9]+ ?: ?exit/N: exit/'; }
conf() { cat > inetd.conf; }
srv() { bb inetd -f -e "$@" 2>err.txt & SP=$!; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
tcp() { local port=$1; shift; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; [ -n "$1" ] && printf "$1" >&3; timeout ${2:-1} cat <&3; exec 3<&-; }
tcp1() { local port=$1; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; printf "$2" >&3; read -t 3 -r l <&3; printf '%s\n' "$l"; exec 3<&-; }
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(float(sys.argv[3]) if len(sys.argv) > 3 else 2)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode().decode('unicode_escape').encode('latin1'))
try:
    d = s.recv(1000)
    print(repr(d) if len(d) < 20 and not d.isascii() else d.decode('latin1').replace('\r', '\\r').replace('\n', '\\n'))
except Exception as e: print('no reply')
EOF_P
}
dayt() { sed -E 's/^[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9]{2} [0-9:]{8} [0-9]{4}/DAYTIME/'; }
conf <<'E'
127.0.0.1:5000 stream tcp nowait root /bin/echo echo ok
E
srv inetd.conf
waitlisten 5000
tcp 5000
stop
EOF_INNER
unshare -rn bash t_inner.sh
## inetd service number too large is looked up by name [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/:[0-9]{4,5}\b/:PORT/g; s/[0-9]+ ?: ?exit/N: exit/'; }
conf() { cat > inetd.conf; }
srv() { bb inetd -f -e "$@" 2>err.txt & SP=$!; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
tcp() { local port=$1; shift; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; [ -n "$1" ] && printf "$1" >&3; timeout ${2:-1} cat <&3; exec 3<&-; }
tcp1() { local port=$1; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; printf "$2" >&3; read -t 3 -r l <&3; printf '%s\n' "$l"; exec 3<&-; }
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(float(sys.argv[3]) if len(sys.argv) > 3 else 2)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode().decode('unicode_escape').encode('latin1'))
try:
    d = s.recv(1000)
    print(repr(d) if len(d) < 20 and not d.isascii() else d.decode('latin1').replace('\r', '\\r').replace('\n', '\\n'))
except Exception as e: print('no reply')
EOF_P
}
dayt() { sed -E 's/^[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9]{2} [0-9:]{8} [0-9]{4}/DAYTIME/'; }
conf <<'E'
127.0.0.1:70000 stream tcp nowait root /bin/echo echo ok
E
srv inetd.conf
sleep 0.3
stop
EOF_INNER
unshare -rn bash t_inner.sh
## inetd unknown service [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/:[0-9]{4,5}\b/:PORT/g; s/[0-9]+ ?: ?exit/N: exit/'; }
conf() { cat > inetd.conf; }
srv() { bb inetd -f -e "$@" 2>err.txt & SP=$!; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
tcp() { local port=$1; shift; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; [ -n "$1" ] && printf "$1" >&3; timeout ${2:-1} cat <&3; exec 3<&-; }
tcp1() { local port=$1; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; printf "$2" >&3; read -t 3 -r l <&3; printf '%s\n' "$l"; exec 3<&-; }
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(float(sys.argv[3]) if len(sys.argv) > 3 else 2)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode().decode('unicode_escape').encode('latin1'))
try:
    d = s.recv(1000)
    print(repr(d) if len(d) < 20 and not d.isascii() else d.decode('latin1').replace('\r', '\\r').replace('\n', '\\n'))
except Exception as e: print('no reply')
EOF_P
}
dayt() { sed -E 's/^[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9]{2} [0-9:]{8} [0-9]{4}/DAYTIME/'; }
conf <<'E'
127.0.0.1:nosuchservice stream tcp nowait root /bin/echo echo ok
E
srv inetd.conf
sleep 0.3
stop
EOF_INNER
unshare -rn bash t_inner.sh
## inetd unknown host [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/:[0-9]{4,5}\b/:PORT/g; s/[0-9]+ ?: ?exit/N: exit/'; }
conf() { cat > inetd.conf; }
srv() { bb inetd -f -e "$@" 2>err.txt & SP=$!; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
tcp() { local port=$1; shift; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; [ -n "$1" ] && printf "$1" >&3; timeout ${2:-1} cat <&3; exec 3<&-; }
tcp1() { local port=$1; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; printf "$2" >&3; read -t 3 -r l <&3; printf '%s\n' "$l"; exec 3<&-; }
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(float(sys.argv[3]) if len(sys.argv) > 3 else 2)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode().decode('unicode_escape').encode('latin1'))
try:
    d = s.recv(1000)
    print(repr(d) if len(d) < 20 and not d.isascii() else d.decode('latin1').replace('\r', '\\r').replace('\n', '\\n'))
except Exception as e: print('no reply')
EOF_P
}
dayt() { sed -E 's/^[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9]{2} [0-9:]{8} [0-9]{4}/DAYTIME/'; }
conf <<'E'
nosuch.invalid:5000 stream tcp nowait root /bin/echo echo ok
E
srv inetd.conf
sleep 0.5
stop
EOF_INNER
unshare -rn bash t_inner.sh
## inetd unix socket [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/:[0-9]{4,5}\b/:PORT/g; s/[0-9]+ ?: ?exit/N: exit/'; }
conf() { cat > inetd.conf; }
srv() { bb inetd -f -e "$@" 2>err.txt & SP=$!; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
tcp() { local port=$1; shift; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; [ -n "$1" ] && printf "$1" >&3; timeout ${2:-1} cat <&3; exec 3<&-; }
tcp1() { local port=$1; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; printf "$2" >&3; read -t 3 -r l <&3; printf '%s\n' "$l"; exec 3<&-; }
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(float(sys.argv[3]) if len(sys.argv) > 3 else 2)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode().decode('unicode_escape').encode('latin1'))
try:
    d = s.recv(1000)
    print(repr(d) if len(d) < 20 and not d.isascii() else d.decode('latin1').replace('\r', '\\r').replace('\n', '\\n'))
except Exception as e: print('no reply')
EOF_P
}
dayt() { sed -E 's/^[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9]{2} [0-9:]{8} [0-9]{4}/DAYTIME/'; }
conf <<'E'
./sock stream unix nowait root /bin/echo echo unix
E
srv inetd.conf
for i in $(seq 100); do [ -S sock ] && break; sleep 0.05; done
python3 - <<'EOF_P'
import socket
s = socket.socket(socket.AF_UNIX); s.connect('./sock'); print(s.recv(100))
EOF_P
stop
ls sock 2>&1 | head -1
EOF_INNER
unshare -rn bash t_inner.sh
## inetd comments and blank lines [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/:[0-9]{4,5}\b/:PORT/g; s/[0-9]+ ?: ?exit/N: exit/'; }
conf() { cat > inetd.conf; }
srv() { bb inetd -f -e "$@" 2>err.txt & SP=$!; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
tcp() { local port=$1; shift; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; [ -n "$1" ] && printf "$1" >&3; timeout ${2:-1} cat <&3; exec 3<&-; }
tcp1() { local port=$1; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; printf "$2" >&3; read -t 3 -r l <&3; printf '%s\n' "$l"; exec 3<&-; }
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(float(sys.argv[3]) if len(sys.argv) > 3 else 2)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode().decode('unicode_escape').encode('latin1'))
try:
    d = s.recv(1000)
    print(repr(d) if len(d) < 20 and not d.isascii() else d.decode('latin1').replace('\r', '\\r').replace('\n', '\\n'))
except Exception as e: print('no reply')
EOF_P
}
dayt() { sed -E 's/^[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9]{2} [0-9:]{8} [0-9]{4}/DAYTIME/'; }
conf <<'E'
# comment

   # indented comment
127.0.0.1:5000 stream tcp nowait root /bin/echo echo ok  # trailing

E
srv inetd.conf
waitlisten 5000
tcp 5000
stop
EOF_INNER
unshare -rn bash t_inner.sh
## inetd tabs and extra spaces [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/:[0-9]{4,5}\b/:PORT/g; s/[0-9]+ ?: ?exit/N: exit/'; }
conf() { cat > inetd.conf; }
srv() { bb inetd -f -e "$@" 2>err.txt & SP=$!; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
tcp() { local port=$1; shift; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; [ -n "$1" ] && printf "$1" >&3; timeout ${2:-1} cat <&3; exec 3<&-; }
tcp1() { local port=$1; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; printf "$2" >&3; read -t 3 -r l <&3; printf '%s\n' "$l"; exec 3<&-; }
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(float(sys.argv[3]) if len(sys.argv) > 3 else 2)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode().decode('unicode_escape').encode('latin1'))
try:
    d = s.recv(1000)
    print(repr(d) if len(d) < 20 and not d.isascii() else d.decode('latin1').replace('\r', '\\r').replace('\n', '\\n'))
except Exception as e: print('no reply')
EOF_P
}
dayt() { sed -E 's/^[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9]{2} [0-9:]{8} [0-9]{4}/DAYTIME/'; }
printf '127.0.0.1:5000\t\tstream   tcp\tnowait   root\t/bin/echo   echo   many   spaces\n' > inetd.conf
srv inetd.conf
waitlisten 5000
tcp 5000
stop
EOF_INNER
unshare -rn bash t_inner.sh
## inetd continuation lines [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/:[0-9]{4,5}\b/:PORT/g; s/[0-9]+ ?: ?exit/N: exit/'; }
conf() { cat > inetd.conf; }
srv() { bb inetd -f -e "$@" 2>err.txt & SP=$!; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
tcp() { local port=$1; shift; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; [ -n "$1" ] && printf "$1" >&3; timeout ${2:-1} cat <&3; exec 3<&-; }
tcp1() { local port=$1; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; printf "$2" >&3; read -t 3 -r l <&3; printf '%s\n' "$l"; exec 3<&-; }
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(float(sys.argv[3]) if len(sys.argv) > 3 else 2)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode().decode('unicode_escape').encode('latin1'))
try:
    d = s.recv(1000)
    print(repr(d) if len(d) < 20 and not d.isascii() else d.decode('latin1').replace('\r', '\\r').replace('\n', '\\n'))
except Exception as e: print('no reply')
EOF_P
}
dayt() { sed -E 's/^[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9]{2} [0-9:]{8} [0-9]{4}/DAYTIME/'; }
printf '127.0.0.1:5000 stream tcp nowait \\\n  root /bin/echo \\\n  echo joined\n' > inetd.conf
cat inetd.conf
srv inetd.conf
waitlisten 5000
tcp 5000
stop
EOF_INNER
unshare -rn bash t_inner.sh
## inetd too few fields [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/:[0-9]{4,5}\b/:PORT/g; s/[0-9]+ ?: ?exit/N: exit/'; }
conf() { cat > inetd.conf; }
srv() { bb inetd -f -e "$@" 2>err.txt & SP=$!; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
tcp() { local port=$1; shift; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; [ -n "$1" ] && printf "$1" >&3; timeout ${2:-1} cat <&3; exec 3<&-; }
tcp1() { local port=$1; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; printf "$2" >&3; read -t 3 -r l <&3; printf '%s\n' "$l"; exec 3<&-; }
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(float(sys.argv[3]) if len(sys.argv) > 3 else 2)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode().decode('unicode_escape').encode('latin1'))
try:
    d = s.recv(1000)
    print(repr(d) if len(d) < 20 and not d.isascii() else d.decode('latin1').replace('\r', '\\r').replace('\n', '\\n'))
except Exception as e: print('no reply')
EOF_P
}
dayt() { sed -E 's/^[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9]{2} [0-9:]{8} [0-9]{4}/DAYTIME/'; }
conf <<'E'
127.0.0.1:5000 stream tcp nowait root
E
srv inetd.conf
sleep 0.3
stop
EOF_INNER
unshare -rn bash t_inner.sh
## inetd bad socket type [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/:[0-9]{4,5}\b/:PORT/g; s/[0-9]+ ?: ?exit/N: exit/'; }
conf() { cat > inetd.conf; }
srv() { bb inetd -f -e "$@" 2>err.txt & SP=$!; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
tcp() { local port=$1; shift; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; [ -n "$1" ] && printf "$1" >&3; timeout ${2:-1} cat <&3; exec 3<&-; }
tcp1() { local port=$1; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; printf "$2" >&3; read -t 3 -r l <&3; printf '%s\n' "$l"; exec 3<&-; }
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(float(sys.argv[3]) if len(sys.argv) > 3 else 2)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode().decode('unicode_escape').encode('latin1'))
try:
    d = s.recv(1000)
    print(repr(d) if len(d) < 20 and not d.isascii() else d.decode('latin1').replace('\r', '\\r').replace('\n', '\\n'))
except Exception as e: print('no reply')
EOF_P
}
dayt() { sed -E 's/^[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9]{2} [0-9:]{8} [0-9]{4}/DAYTIME/'; }
conf <<'E'
127.0.0.1:5000 bogus tcp nowait root /bin/echo echo
E
srv inetd.conf
sleep 0.3
stop
EOF_INNER
unshare -rn bash t_inner.sh
## inetd raw and rdm socket types [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/:[0-9]{4,5}\b/:PORT/g; s/[0-9]+ ?: ?exit/N: exit/'; }
conf() { cat > inetd.conf; }
srv() { bb inetd -f -e "$@" 2>err.txt & SP=$!; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
tcp() { local port=$1; shift; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; [ -n "$1" ] && printf "$1" >&3; timeout ${2:-1} cat <&3; exec 3<&-; }
tcp1() { local port=$1; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; printf "$2" >&3; read -t 3 -r l <&3; printf '%s\n' "$l"; exec 3<&-; }
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(float(sys.argv[3]) if len(sys.argv) > 3 else 2)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode().decode('unicode_escape').encode('latin1'))
try:
    d = s.recv(1000)
    print(repr(d) if len(d) < 20 and not d.isascii() else d.decode('latin1').replace('\r', '\\r').replace('\n', '\\n'))
except Exception as e: print('no reply')
EOF_P
}
dayt() { sed -E 's/^[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9]{2} [0-9:]{8} [0-9]{4}/DAYTIME/'; }
conf <<'E'
127.0.0.1:5000 raw tcp nowait root /bin/echo echo
127.0.0.1:5001 rdm udp nowait root /bin/echo echo
127.0.0.1:5002 seqpacket tcp nowait root /bin/echo echo
E
srv inetd.conf
sleep 0.3
stop
EOF_INNER
unshare -rn bash t_inner.sh
## inetd bad protocol [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/:[0-9]{4,5}\b/:PORT/g; s/[0-9]+ ?: ?exit/N: exit/'; }
conf() { cat > inetd.conf; }
srv() { bb inetd -f -e "$@" 2>err.txt & SP=$!; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
tcp() { local port=$1; shift; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; [ -n "$1" ] && printf "$1" >&3; timeout ${2:-1} cat <&3; exec 3<&-; }
tcp1() { local port=$1; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; printf "$2" >&3; read -t 3 -r l <&3; printf '%s\n' "$l"; exec 3<&-; }
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(float(sys.argv[3]) if len(sys.argv) > 3 else 2)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode().decode('unicode_escape').encode('latin1'))
try:
    d = s.recv(1000)
    print(repr(d) if len(d) < 20 and not d.isascii() else d.decode('latin1').replace('\r', '\\r').replace('\n', '\\n'))
except Exception as e: print('no reply')
EOF_P
}
dayt() { sed -E 's/^[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9]{2} [0-9:]{8} [0-9]{4}/DAYTIME/'; }
conf <<'E'
127.0.0.1:5000 stream sctp nowait root /bin/echo echo
E
srv inetd.conf
sleep 0.3
stop
EOF_INNER
unshare -rn bash t_inner.sh
## inetd stream with udp is a mixup [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/:[0-9]{4,5}\b/:PORT/g; s/[0-9]+ ?: ?exit/N: exit/'; }
conf() { cat > inetd.conf; }
srv() { bb inetd -f -e "$@" 2>err.txt & SP=$!; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
tcp() { local port=$1; shift; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; [ -n "$1" ] && printf "$1" >&3; timeout ${2:-1} cat <&3; exec 3<&-; }
tcp1() { local port=$1; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; printf "$2" >&3; read -t 3 -r l <&3; printf '%s\n' "$l"; exec 3<&-; }
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(float(sys.argv[3]) if len(sys.argv) > 3 else 2)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode().decode('unicode_escape').encode('latin1'))
try:
    d = s.recv(1000)
    print(repr(d) if len(d) < 20 and not d.isascii() else d.decode('latin1').replace('\r', '\\r').replace('\n', '\\n'))
except Exception as e: print('no reply')
EOF_P
}
dayt() { sed -E 's/^[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9]{2} [0-9:]{8} [0-9]{4}/DAYTIME/'; }
conf <<'E'
127.0.0.1:5000 stream udp nowait root /bin/echo echo
127.0.0.1:5001 dgram tcp nowait root /bin/echo echo
E
srv inetd.conf
sleep 0.3
stop
EOF_INNER
unshare -rn bash t_inner.sh
## inetd bad wait field [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/:[0-9]{4,5}\b/:PORT/g; s/[0-9]+ ?: ?exit/N: exit/'; }
conf() { cat > inetd.conf; }
srv() { bb inetd -f -e "$@" 2>err.txt & SP=$!; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
tcp() { local port=$1; shift; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; [ -n "$1" ] && printf "$1" >&3; timeout ${2:-1} cat <&3; exec 3<&-; }
tcp1() { local port=$1; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; printf "$2" >&3; read -t 3 -r l <&3; printf '%s\n' "$l"; exec 3<&-; }
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(float(sys.argv[3]) if len(sys.argv) > 3 else 2)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode().decode('unicode_escape').encode('latin1'))
try:
    d = s.recv(1000)
    print(repr(d) if len(d) < 20 and not d.isascii() else d.decode('latin1').replace('\r', '\\r').replace('\n', '\\n'))
except Exception as e: print('no reply')
EOF_P
}
dayt() { sed -E 's/^[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9]{2} [0-9:]{8} [0-9]{4}/DAYTIME/'; }
conf <<'E'
127.0.0.1:5000 stream tcp maybe root /bin/echo echo
127.0.0.1:5001 stream tcp nowaitx root /bin/echo echo
E
srv inetd.conf
sleep 0.3
stop
EOF_INNER
unshare -rn bash t_inner.sh
## inetd rpc services are not supported [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/:[0-9]{4,5}\b/:PORT/g; s/[0-9]+ ?: ?exit/N: exit/'; }
conf() { cat > inetd.conf; }
srv() { bb inetd -f -e "$@" 2>err.txt & SP=$!; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
tcp() { local port=$1; shift; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; [ -n "$1" ] && printf "$1" >&3; timeout ${2:-1} cat <&3; exec 3<&-; }
tcp1() { local port=$1; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; printf "$2" >&3; read -t 3 -r l <&3; printf '%s\n' "$l"; exec 3<&-; }
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(float(sys.argv[3]) if len(sys.argv) > 3 else 2)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode().decode('unicode_escape').encode('latin1'))
try:
    d = s.recv(1000)
    print(repr(d) if len(d) < 20 and not d.isascii() else d.decode('latin1').replace('\r', '\\r').replace('\n', '\\n'))
except Exception as e: print('no reply')
EOF_P
}
dayt() { sed -E 's/^[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9]{2} [0-9:]{8} [0-9]{4}/DAYTIME/'; }
conf <<'E'
127.0.0.1:5000/1 stream rpc/tcp wait root /bin/echo echo
E
srv inetd.conf
sleep 0.3
stop
EOF_INNER
unshare -rn bash t_inner.sh
## inetd unknown internal service [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/:[0-9]{4,5}\b/:PORT/g; s/[0-9]+ ?: ?exit/N: exit/'; }
conf() { cat > inetd.conf; }
srv() { bb inetd -f -e "$@" 2>err.txt & SP=$!; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
tcp() { local port=$1; shift; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; [ -n "$1" ] && printf "$1" >&3; timeout ${2:-1} cat <&3; exec 3<&-; }
tcp1() { local port=$1; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; printf "$2" >&3; read -t 3 -r l <&3; printf '%s\n' "$l"; exec 3<&-; }
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(float(sys.argv[3]) if len(sys.argv) > 3 else 2)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode().decode('unicode_escape').encode('latin1'))
try:
    d = s.recv(1000)
    print(repr(d) if len(d) < 20 and not d.isascii() else d.decode('latin1').replace('\r', '\\r').replace('\n', '\\n'))
except Exception as e: print('no reply')
EOF_P
}
dayt() { sed -E 's/^[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9]{2} [0-9:]{8} [0-9]{4}/DAYTIME/'; }
conf <<'E'
127.0.0.1:5000 stream tcp nowait root internal
E
srv inetd.conf
sleep 0.3
stop
EOF_INNER
unshare -rn bash t_inner.sh
## inetd internal stream must be nowait and dgram wait [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/:[0-9]{4,5}\b/:PORT/g; s/[0-9]+ ?: ?exit/N: exit/'; }
conf() { cat > inetd.conf; }
srv() { bb inetd -f -e "$@" 2>err.txt & SP=$!; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
tcp() { local port=$1; shift; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; [ -n "$1" ] && printf "$1" >&3; timeout ${2:-1} cat <&3; exec 3<&-; }
tcp1() { local port=$1; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; printf "$2" >&3; read -t 3 -r l <&3; printf '%s\n' "$l"; exec 3<&-; }
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(float(sys.argv[3]) if len(sys.argv) > 3 else 2)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode().decode('unicode_escape').encode('latin1'))
try:
    d = s.recv(1000)
    print(repr(d) if len(d) < 20 and not d.isascii() else d.decode('latin1').replace('\r', '\\r').replace('\n', '\\n'))
except Exception as e: print('no reply')
EOF_P
}
dayt() { sed -E 's/^[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9]{2} [0-9:]{8} [0-9]{4}/DAYTIME/'; }
conf <<'E'
127.0.0.1:echo stream tcp wait root internal
127.0.0.1:echo dgram udp nowait root internal
E
srv inetd.conf
sleep 0.3
stop
EOF_INNER
unshare -rn bash t_inner.sh
## inetd internal with a raw socket is just a program [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/:[0-9]{4,5}\b/:PORT/g; s/[0-9]+ ?: ?exit/N: exit/'; }
conf() { cat > inetd.conf; }
srv() { bb inetd -f -e "$@" 2>err.txt & SP=$!; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
tcp() { local port=$1; shift; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; [ -n "$1" ] && printf "$1" >&3; timeout ${2:-1} cat <&3; exec 3<&-; }
tcp1() { local port=$1; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; printf "$2" >&3; read -t 3 -r l <&3; printf '%s\n' "$l"; exec 3<&-; }
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(float(sys.argv[3]) if len(sys.argv) > 3 else 2)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode().decode('unicode_escape').encode('latin1'))
try:
    d = s.recv(1000)
    print(repr(d) if len(d) < 20 and not d.isascii() else d.decode('latin1').replace('\r', '\\r').replace('\n', '\\n'))
except Exception as e: print('no reply')
EOF_P
}
dayt() { sed -E 's/^[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9]{2} [0-9:]{8} [0-9]{4}/DAYTIME/'; }
conf <<'E'
127.0.0.1:echo raw udp wait root internal
E
srv inetd.conf
sleep 0.3
stop
EOF_INNER
unshare -rn bash t_inner.sh
## inetd bad max in nowait.max [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/:[0-9]{4,5}\b/:PORT/g; s/[0-9]+ ?: ?exit/N: exit/'; }
conf() { cat > inetd.conf; }
srv() { bb inetd -f -e "$@" 2>err.txt & SP=$!; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
tcp() { local port=$1; shift; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; [ -n "$1" ] && printf "$1" >&3; timeout ${2:-1} cat <&3; exec 3<&-; }
tcp1() { local port=$1; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; printf "$2" >&3; read -t 3 -r l <&3; printf '%s\n' "$l"; exec 3<&-; }
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(float(sys.argv[3]) if len(sys.argv) > 3 else 2)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode().decode('unicode_escape').encode('latin1'))
try:
    d = s.recv(1000)
    print(repr(d) if len(d) < 20 and not d.isascii() else d.decode('latin1').replace('\r', '\\r').replace('\n', '\\n'))
except Exception as e: print('no reply')
EOF_P
}
dayt() { sed -E 's/^[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9]{2} [0-9:]{8} [0-9]{4}/DAYTIME/'; }
conf <<'E'
127.0.0.1:5000 stream tcp nowait.x root /bin/echo echo
E
srv inetd.conf
sleep 0.3
stop
EOF_INNER
unshare -rn bash t_inner.sh
## inetd missing config file [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/:[0-9]{4,5}\b/:PORT/g; s/[0-9]+ ?: ?exit/N: exit/'; }
conf() { cat > inetd.conf; }
srv() { bb inetd -f -e "$@" 2>err.txt & SP=$!; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
tcp() { local port=$1; shift; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; [ -n "$1" ] && printf "$1" >&3; timeout ${2:-1} cat <&3; exec 3<&-; }
tcp1() { local port=$1; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; printf "$2" >&3; read -t 3 -r l <&3; printf '%s\n' "$l"; exec 3<&-; }
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(float(sys.argv[3]) if len(sys.argv) > 3 else 2)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode().decode('unicode_escape').encode('latin1'))
try:
    d = s.recv(1000)
    print(repr(d) if len(d) < 20 and not d.isascii() else d.decode('latin1').replace('\r', '\\r').replace('\n', '\\n'))
except Exception as e: print('no reply')
EOF_P
}
dayt() { sed -E 's/^[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9]{2} [0-9:]{8} [0-9]{4}/DAYTIME/'; }
bb inetd -f -e nosuch.conf 2>&1; echo rc=$?
sleep 0.2
EOF_INNER
unshare -rn bash t_inner.sh
## inetd default config file [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/:[0-9]{4,5}\b/:PORT/g; s/[0-9]+ ?: ?exit/N: exit/'; }
conf() { cat > inetd.conf; }
srv() { bb inetd -f -e "$@" 2>err.txt & SP=$!; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
tcp() { local port=$1; shift; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; [ -n "$1" ] && printf "$1" >&3; timeout ${2:-1} cat <&3; exec 3<&-; }
tcp1() { local port=$1; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; printf "$2" >&3; read -t 3 -r l <&3; printf '%s\n' "$l"; exec 3<&-; }
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(float(sys.argv[3]) if len(sys.argv) > 3 else 2)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode().decode('unicode_escape').encode('latin1'))
try:
    d = s.recv(1000)
    print(repr(d) if len(d) < 20 and not d.isascii() else d.decode('latin1').replace('\r', '\\r').replace('\n', '\\n'))
except Exception as e: print('no reply')
EOF_P
}
dayt() { sed -E 's/^[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9]{2} [0-9:]{8} [0-9]{4}/DAYTIME/'; }
bb inetd -f -e 2>&1 & SP=$!
sleep 0.5
kill $SP; wait $SP 2>/dev/null; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## inetd empty config file [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/:[0-9]{4,5}\b/:PORT/g; s/[0-9]+ ?: ?exit/N: exit/'; }
conf() { cat > inetd.conf; }
srv() { bb inetd -f -e "$@" 2>err.txt & SP=$!; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
tcp() { local port=$1; shift; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; [ -n "$1" ] && printf "$1" >&3; timeout ${2:-1} cat <&3; exec 3<&-; }
tcp1() { local port=$1; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; printf "$2" >&3; read -t 3 -r l <&3; printf '%s\n' "$l"; exec 3<&-; }
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(float(sys.argv[3]) if len(sys.argv) > 3 else 2)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode().decode('unicode_escape').encode('latin1'))
try:
    d = s.recv(1000)
    print(repr(d) if len(d) < 20 and not d.isascii() else d.decode('latin1').replace('\r', '\\r').replace('\n', '\\n'))
except Exception as e: print('no reply')
EOF_P
}
dayt() { sed -E 's/^[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9]{2} [0-9:]{8} [0-9]{4}/DAYTIME/'; }
conf </dev/null
srv inetd.conf
sleep 0.3
stop
EOF_INNER
unshare -rn bash t_inner.sh
## inetd duplicate lines bind once [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/:[0-9]{4,5}\b/:PORT/g; s/[0-9]+ ?: ?exit/N: exit/'; }
conf() { cat > inetd.conf; }
srv() { bb inetd -f -e "$@" 2>err.txt & SP=$!; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
tcp() { local port=$1; shift; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; [ -n "$1" ] && printf "$1" >&3; timeout ${2:-1} cat <&3; exec 3<&-; }
tcp1() { local port=$1; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; printf "$2" >&3; read -t 3 -r l <&3; printf '%s\n' "$l"; exec 3<&-; }
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(float(sys.argv[3]) if len(sys.argv) > 3 else 2)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode().decode('unicode_escape').encode('latin1'))
try:
    d = s.recv(1000)
    print(repr(d) if len(d) < 20 and not d.isascii() else d.decode('latin1').replace('\r', '\\r').replace('\n', '\\n'))
except Exception as e: print('no reply')
EOF_P
}
dayt() { sed -E 's/^[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9]{2} [0-9:]{8} [0-9]{4}/DAYTIME/'; }
conf <<'E'
127.0.0.1:5000 stream tcp nowait root /bin/echo echo one
127.0.0.1:5000 stream tcp nowait root /bin/echo echo two
E
srv inetd.conf
waitlisten 5000
tcp 5000
stop
EOF_INNER
unshare -rn bash t_inner.sh
## inetd address in use [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/:[0-9]{4,5}\b/:PORT/g; s/[0-9]+ ?: ?exit/N: exit/'; }
conf() { cat > inetd.conf; }
srv() { bb inetd -f -e "$@" 2>err.txt & SP=$!; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
tcp() { local port=$1; shift; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; [ -n "$1" ] && printf "$1" >&3; timeout ${2:-1} cat <&3; exec 3<&-; }
tcp1() { local port=$1; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; printf "$2" >&3; read -t 3 -r l <&3; printf '%s\n' "$l"; exec 3<&-; }
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(float(sys.argv[3]) if len(sys.argv) > 3 else 2)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode().decode('unicode_escape').encode('latin1'))
try:
    d = s.recv(1000)
    print(repr(d) if len(d) < 20 and not d.isascii() else d.decode('latin1').replace('\r', '\\r').replace('\n', '\\n'))
except Exception as e: print('no reply')
EOF_P
}
dayt() { sed -E 's/^[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9]{2} [0-9:]{8} [0-9]{4}/DAYTIME/'; }
python3 - <<'EOF_P' &
import socket, time
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 0); s.bind(('127.0.0.1', 5000)); s.listen(1); open('ready', 'w').close(); time.sleep(3)
EOF_P
waitfor ready
conf <<'E'
127.0.0.1:5000 stream tcp nowait root /bin/echo echo
E
srv inetd.conf
sleep 0.5
stop
EOF_INNER
unshare -rn bash t_inner.sh
## inetd -q sets the backlog [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/:[0-9]{4,5}\b/:PORT/g; s/[0-9]+ ?: ?exit/N: exit/'; }
conf() { cat > inetd.conf; }
srv() { bb inetd -f -e "$@" 2>err.txt & SP=$!; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
tcp() { local port=$1; shift; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; [ -n "$1" ] && printf "$1" >&3; timeout ${2:-1} cat <&3; exec 3<&-; }
tcp1() { local port=$1; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; printf "$2" >&3; read -t 3 -r l <&3; printf '%s\n' "$l"; exec 3<&-; }
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(float(sys.argv[3]) if len(sys.argv) > 3 else 2)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode().decode('unicode_escape').encode('latin1'))
try:
    d = s.recv(1000)
    print(repr(d) if len(d) < 20 and not d.isascii() else d.decode('latin1').replace('\r', '\\r').replace('\n', '\\n'))
except Exception as e: print('no reply')
EOF_P
}
dayt() { sed -E 's/^[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9]{2} [0-9:]{8} [0-9]{4}/DAYTIME/'; }
conf <<'E'
127.0.0.1:echo stream tcp nowait root internal
E
srv -q 5 inetd.conf
waitlisten 7
tcp 7 'q\n'
stop
EOF_INNER
unshare -rn bash t_inner.sh
## inetd -q bad [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/:[0-9]{4,5}\b/:PORT/g; s/[0-9]+ ?: ?exit/N: exit/'; }
conf() { cat > inetd.conf; }
srv() { bb inetd -f -e "$@" 2>err.txt & SP=$!; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
tcp() { local port=$1; shift; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; [ -n "$1" ] && printf "$1" >&3; timeout ${2:-1} cat <&3; exec 3<&-; }
tcp1() { local port=$1; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; printf "$2" >&3; read -t 3 -r l <&3; printf '%s\n' "$l"; exec 3<&-; }
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(float(sys.argv[3]) if len(sys.argv) > 3 else 2)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode().decode('unicode_escape').encode('latin1'))
try:
    d = s.recv(1000)
    print(repr(d) if len(d) < 20 and not d.isascii() else d.decode('latin1').replace('\r', '\\r').replace('\n', '\\n'))
except Exception as e: print('no reply')
EOF_P
}
dayt() { sed -E 's/^[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9]{2} [0-9:]{8} [0-9]{4}/DAYTIME/'; }
conf </dev/null
bb inetd -f -e -q x inetd.conf 2>&1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## inetd -R bad [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/:[0-9]{4,5}\b/:PORT/g; s/[0-9]+ ?: ?exit/N: exit/'; }
conf() { cat > inetd.conf; }
srv() { bb inetd -f -e "$@" 2>err.txt & SP=$!; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
tcp() { local port=$1; shift; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; [ -n "$1" ] && printf "$1" >&3; timeout ${2:-1} cat <&3; exec 3<&-; }
tcp1() { local port=$1; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; printf "$2" >&3; read -t 3 -r l <&3; printf '%s\n' "$l"; exec 3<&-; }
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(float(sys.argv[3]) if len(sys.argv) > 3 else 2)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode().decode('unicode_escape').encode('latin1'))
try:
    d = s.recv(1000)
    print(repr(d) if len(d) < 20 and not d.isascii() else d.decode('latin1').replace('\r', '\\r').replace('\n', '\\n'))
except Exception as e: print('no reply')
EOF_P
}
dayt() { sed -E 's/^[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9]{2} [0-9:]{8} [0-9]{4}/DAYTIME/'; }
conf </dev/null
bb inetd -f -e -R x inetd.conf 2>&1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## inetd bad option [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/:[0-9]{4,5}\b/:PORT/g; s/[0-9]+ ?: ?exit/N: exit/'; }
conf() { cat > inetd.conf; }
srv() { bb inetd -f -e "$@" 2>err.txt & SP=$!; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
tcp() { local port=$1; shift; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; [ -n "$1" ] && printf "$1" >&3; timeout ${2:-1} cat <&3; exec 3<&-; }
tcp1() { local port=$1; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; printf "$2" >&3; read -t 3 -r l <&3; printf '%s\n' "$l"; exec 3<&-; }
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(float(sys.argv[3]) if len(sys.argv) > 3 else 2)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode().decode('unicode_escape').encode('latin1'))
try:
    d = s.recv(1000)
    print(repr(d) if len(d) < 20 and not d.isascii() else d.decode('latin1').replace('\r', '\\r').replace('\n', '\\n'))
except Exception as e: print('no reply')
EOF_P
}
dayt() { sed -E 's/^[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9]{2} [0-9:]{8} [0-9]{4}/DAYTIME/'; }
bb inetd -z 2>&1 | head -3; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## inetd -R limits the connections per minute [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/:[0-9]{4,5}\b/:PORT/g; s/[0-9]+ ?: ?exit/N: exit/'; }
conf() { cat > inetd.conf; }
srv() { bb inetd -f -e "$@" 2>err.txt & SP=$!; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
tcp() { local port=$1; shift; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; [ -n "$1" ] && printf "$1" >&3; timeout ${2:-1} cat <&3; exec 3<&-; }
tcp1() { local port=$1; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; printf "$2" >&3; read -t 3 -r l <&3; printf '%s\n' "$l"; exec 3<&-; }
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(float(sys.argv[3]) if len(sys.argv) > 3 else 2)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode().decode('unicode_escape').encode('latin1'))
try:
    d = s.recv(1000)
    print(repr(d) if len(d) < 20 and not d.isascii() else d.decode('latin1').replace('\r', '\\r').replace('\n', '\\n'))
except Exception as e: print('no reply')
EOF_P
}
dayt() { sed -E 's/^[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9]{2} [0-9:]{8} [0-9]{4}/DAYTIME/'; }
conf <<'E'
127.0.0.1:5000 stream tcp nowait root /bin/echo echo ok
E
srv -R 2 inetd.conf
waitlisten 5000
for i in 1 2 3; do tcp 5000 '' 1; echo "c$i"; done
sleep 0.3
stop
EOF_INNER
unshare -rn bash t_inner.sh
## inetd nowait.max limits the connections per minute [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/:[0-9]{4,5}\b/:PORT/g; s/[0-9]+ ?: ?exit/N: exit/'; }
conf() { cat > inetd.conf; }
srv() { bb inetd -f -e "$@" 2>err.txt & SP=$!; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
tcp() { local port=$1; shift; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; [ -n "$1" ] && printf "$1" >&3; timeout ${2:-1} cat <&3; exec 3<&-; }
tcp1() { local port=$1; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; printf "$2" >&3; read -t 3 -r l <&3; printf '%s\n' "$l"; exec 3<&-; }
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(float(sys.argv[3]) if len(sys.argv) > 3 else 2)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode().decode('unicode_escape').encode('latin1'))
try:
    d = s.recv(1000)
    print(repr(d) if len(d) < 20 and not d.isascii() else d.decode('latin1').replace('\r', '\\r').replace('\n', '\\n'))
except Exception as e: print('no reply')
EOF_P
}
dayt() { sed -E 's/^[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9]{2} [0-9:]{8} [0-9]{4}/DAYTIME/'; }
conf <<'E'
127.0.0.1:5000 stream tcp nowait.2 root /bin/echo echo ok
E
srv inetd.conf
waitlisten 5000
for i in 1 2 3; do tcp 5000 '' 1; echo "c$i"; done
sleep 0.3
ss -ltn | grep -c ':5000 '
stop
EOF_INNER
unshare -rn bash t_inner.sh
## inetd paused service comes back after a minute [timeout=120]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/:[0-9]{4,5}\b/:PORT/g; s/[0-9]+ ?: ?exit/N: exit/'; }
conf() { cat > inetd.conf; }
srv() { bb inetd -f -e "$@" 2>err.txt & SP=$!; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
tcp() { local port=$1; shift; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; [ -n "$1" ] && printf "$1" >&3; timeout ${2:-1} cat <&3; exec 3<&-; }
tcp1() { local port=$1; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; printf "$2" >&3; read -t 3 -r l <&3; printf '%s\n' "$l"; exec 3<&-; }
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(float(sys.argv[3]) if len(sys.argv) > 3 else 2)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode().decode('unicode_escape').encode('latin1'))
try:
    d = s.recv(1000)
    print(repr(d) if len(d) < 20 and not d.isascii() else d.decode('latin1').replace('\r', '\\r').replace('\n', '\\n'))
except Exception as e: print('no reply')
EOF_P
}
dayt() { sed -E 's/^[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9]{2} [0-9:]{8} [0-9]{4}/DAYTIME/'; }
conf <<'E'
127.0.0.1:5000 stream tcp nowait.1 root /bin/echo echo ok
E
srv inetd.conf
waitlisten 5000
tcp 5000 '' 1
sleep 0.3
ss -ltn | grep -c ':5000 '
sleep 61
ss -ltn | grep -c ':5000 '
tcp 5000 '' 1
stop
EOF_INNER
unshare -rn bash t_inner.sh
## inetd without -f daemonizes [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/:[0-9]{4,5}\b/:PORT/g; s/[0-9]+ ?: ?exit/N: exit/'; }
conf() { cat > inetd.conf; }
srv() { bb inetd -f -e "$@" 2>err.txt & SP=$!; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
tcp() { local port=$1; shift; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; [ -n "$1" ] && printf "$1" >&3; timeout ${2:-1} cat <&3; exec 3<&-; }
tcp1() { local port=$1; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; printf "$2" >&3; read -t 3 -r l <&3; printf '%s\n' "$l"; exec 3<&-; }
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(float(sys.argv[3]) if len(sys.argv) > 3 else 2)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode().decode('unicode_escape').encode('latin1'))
try:
    d = s.recv(1000)
    print(repr(d) if len(d) < 20 and not d.isascii() else d.decode('latin1').replace('\r', '\\r').replace('\n', '\\n'))
except Exception as e: print('no reply')
EOF_P
}
dayt() { sed -E 's/^[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9]{2} [0-9:]{8} [0-9]{4}/DAYTIME/'; }
conf <<'E'
127.0.0.1:echo stream tcp nowait root internal
E
bb inetd -e inetd.conf; echo rc=$?
waitlisten 7
tcp 7 'daemon\n'
pid=$(ss -ltnp | grep ':7 ' | sed -E 's/.*pid=([0-9]+).*/\1/'); kill $pid; sleep 0.3; ss -ltn | grep -c ':7 '
EOF_INNER
unshare -rn bash t_inner.sh
## inetd SIGHUP adds a service [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/:[0-9]{4,5}\b/:PORT/g; s/[0-9]+ ?: ?exit/N: exit/'; }
conf() { cat > inetd.conf; }
srv() { bb inetd -f -e "$@" 2>err.txt & SP=$!; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
tcp() { local port=$1; shift; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; [ -n "$1" ] && printf "$1" >&3; timeout ${2:-1} cat <&3; exec 3<&-; }
tcp1() { local port=$1; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; printf "$2" >&3; read -t 3 -r l <&3; printf '%s\n' "$l"; exec 3<&-; }
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(float(sys.argv[3]) if len(sys.argv) > 3 else 2)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode().decode('unicode_escape').encode('latin1'))
try:
    d = s.recv(1000)
    print(repr(d) if len(d) < 20 and not d.isascii() else d.decode('latin1').replace('\r', '\\r').replace('\n', '\\n'))
except Exception as e: print('no reply')
EOF_P
}
dayt() { sed -E 's/^[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9]{2} [0-9:]{8} [0-9]{4}/DAYTIME/'; }
conf <<'E'
127.0.0.1:echo stream tcp nowait root internal
E
srv inetd.conf
waitlisten 7
conf <<'E'
127.0.0.1:echo stream tcp nowait root internal
127.0.0.1:discard stream tcp nowait root internal
E
kill -HUP $SP
waitlisten 9
ss -ltn | grep -cE ':(7|9) '
stop
EOF_INNER
unshare -rn bash t_inner.sh
## inetd SIGHUP removes a service [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/:[0-9]{4,5}\b/:PORT/g; s/[0-9]+ ?: ?exit/N: exit/'; }
conf() { cat > inetd.conf; }
srv() { bb inetd -f -e "$@" 2>err.txt & SP=$!; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
tcp() { local port=$1; shift; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; [ -n "$1" ] && printf "$1" >&3; timeout ${2:-1} cat <&3; exec 3<&-; }
tcp1() { local port=$1; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; printf "$2" >&3; read -t 3 -r l <&3; printf '%s\n' "$l"; exec 3<&-; }
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(float(sys.argv[3]) if len(sys.argv) > 3 else 2)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode().decode('unicode_escape').encode('latin1'))
try:
    d = s.recv(1000)
    print(repr(d) if len(d) < 20 and not d.isascii() else d.decode('latin1').replace('\r', '\\r').replace('\n', '\\n'))
except Exception as e: print('no reply')
EOF_P
}
dayt() { sed -E 's/^[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9]{2} [0-9:]{8} [0-9]{4}/DAYTIME/'; }
conf <<'E'
127.0.0.1:echo stream tcp nowait root internal
127.0.0.1:discard stream tcp nowait root internal
E
srv inetd.conf
waitlisten 9
conf <<'E'
127.0.0.1:echo stream tcp nowait root internal
E
kill -HUP $SP
sleep 0.5
ss -ltn | grep -cE ':(7|9) '
ss -ltn | grep -c ':9 '
stop
EOF_INNER
unshare -rn bash t_inner.sh
## inetd SIGHUP changes the program [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/:[0-9]{4,5}\b/:PORT/g; s/[0-9]+ ?: ?exit/N: exit/'; }
conf() { cat > inetd.conf; }
srv() { bb inetd -f -e "$@" 2>err.txt & SP=$!; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
tcp() { local port=$1; shift; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; [ -n "$1" ] && printf "$1" >&3; timeout ${2:-1} cat <&3; exec 3<&-; }
tcp1() { local port=$1; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; printf "$2" >&3; read -t 3 -r l <&3; printf '%s\n' "$l"; exec 3<&-; }
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(float(sys.argv[3]) if len(sys.argv) > 3 else 2)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode().decode('unicode_escape').encode('latin1'))
try:
    d = s.recv(1000)
    print(repr(d) if len(d) < 20 and not d.isascii() else d.decode('latin1').replace('\r', '\\r').replace('\n', '\\n'))
except Exception as e: print('no reply')
EOF_P
}
dayt() { sed -E 's/^[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9]{2} [0-9:]{8} [0-9]{4}/DAYTIME/'; }
conf <<'E'
127.0.0.1:5000 stream tcp nowait root /bin/echo echo old
E
srv inetd.conf
waitlisten 5000
tcp 5000
conf <<'E'
127.0.0.1:5000 stream tcp nowait root /bin/echo echo new
E
kill -HUP $SP
sleep 0.5
tcp 5000
stop
EOF_INNER
unshare -rn bash t_inner.sh
## inetd SIGHUP changes the listening address [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/:[0-9]{4,5}\b/:PORT/g; s/[0-9]+ ?: ?exit/N: exit/'; }
conf() { cat > inetd.conf; }
srv() { bb inetd -f -e "$@" 2>err.txt & SP=$!; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
tcp() { local port=$1; shift; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; [ -n "$1" ] && printf "$1" >&3; timeout ${2:-1} cat <&3; exec 3<&-; }
tcp1() { local port=$1; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; printf "$2" >&3; read -t 3 -r l <&3; printf '%s\n' "$l"; exec 3<&-; }
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(float(sys.argv[3]) if len(sys.argv) > 3 else 2)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode().decode('unicode_escape').encode('latin1'))
try:
    d = s.recv(1000)
    print(repr(d) if len(d) < 20 and not d.isascii() else d.decode('latin1').replace('\r', '\\r').replace('\n', '\\n'))
except Exception as e: print('no reply')
EOF_P
}
dayt() { sed -E 's/^[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9]{2} [0-9:]{8} [0-9]{4}/DAYTIME/'; }
conf <<'E'
127.0.0.1:5000 stream tcp nowait root /bin/echo echo old
E
srv inetd.conf
waitlisten 5000
conf <<'E'
127.0.0.2:5000 stream tcp nowait root /bin/echo echo moved
E
kill -HUP $SP
sleep 0.5
ss -ltn | grep ':5000 ' | awk '{print $4}'
stop
EOF_INNER
unshare -rn bash t_inner.sh
## inetd SIGHUP with a broken file keeps running [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/:[0-9]{4,5}\b/:PORT/g; s/[0-9]+ ?: ?exit/N: exit/'; }
conf() { cat > inetd.conf; }
srv() { bb inetd -f -e "$@" 2>err.txt & SP=$!; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
tcp() { local port=$1; shift; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; [ -n "$1" ] && printf "$1" >&3; timeout ${2:-1} cat <&3; exec 3<&-; }
tcp1() { local port=$1; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; printf "$2" >&3; read -t 3 -r l <&3; printf '%s\n' "$l"; exec 3<&-; }
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(float(sys.argv[3]) if len(sys.argv) > 3 else 2)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode().decode('unicode_escape').encode('latin1'))
try:
    d = s.recv(1000)
    print(repr(d) if len(d) < 20 and not d.isascii() else d.decode('latin1').replace('\r', '\\r').replace('\n', '\\n'))
except Exception as e: print('no reply')
EOF_P
}
dayt() { sed -E 's/^[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9]{2} [0-9:]{8} [0-9]{4}/DAYTIME/'; }
conf <<'E'
127.0.0.1:echo stream tcp nowait root internal
E
srv inetd.conf
waitlisten 7
rm inetd.conf
kill -HUP $SP
sleep 0.5
tcp 7 'still\n'
stop
EOF_INNER
unshare -rn bash t_inner.sh
## inetd SIGHUP: nowait replaces wait [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/:[0-9]{4,5}\b/:PORT/g; s/[0-9]+ ?: ?exit/N: exit/'; }
conf() { cat > inetd.conf; }
srv() { bb inetd -f -e "$@" 2>err.txt & SP=$!; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
tcp() { local port=$1; shift; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; [ -n "$1" ] && printf "$1" >&3; timeout ${2:-1} cat <&3; exec 3<&-; }
tcp1() { local port=$1; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; printf "$2" >&3; read -t 3 -r l <&3; printf '%s\n' "$l"; exec 3<&-; }
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(float(sys.argv[3]) if len(sys.argv) > 3 else 2)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode().decode('unicode_escape').encode('latin1'))
try:
    d = s.recv(1000)
    print(repr(d) if len(d) < 20 and not d.isascii() else d.decode('latin1').replace('\r', '\\r').replace('\n', '\\n'))
except Exception as e: print('no reply')
EOF_P
}
dayt() { sed -E 's/^[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9]{2} [0-9:]{8} [0-9]{4}/DAYTIME/'; }
cat > svc.py <<'E'
import socket
s = socket.fromfd(0, socket.AF_INET, socket.SOCK_STREAM)
c, a = s.accept(); c.send(b'w\n'); c.close()
E
conf <<'E'
127.0.0.1:5000 stream tcp wait root /usr/bin/python3 python3 svc.py
E
srv inetd.conf
waitlisten 5000
conf <<'E'
127.0.0.1:5000 stream tcp nowait root /bin/echo echo n
E
kill -HUP $SP
sleep 0.5
tcp 5000
tcp 5000
stop
EOF_INNER
unshare -rn bash t_inner.sh
## inetd SIGTERM exits cleanly [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/:[0-9]{4,5}\b/:PORT/g; s/[0-9]+ ?: ?exit/N: exit/'; }
conf() { cat > inetd.conf; }
srv() { bb inetd -f -e "$@" 2>err.txt & SP=$!; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
tcp() { local port=$1; shift; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; [ -n "$1" ] && printf "$1" >&3; timeout ${2:-1} cat <&3; exec 3<&-; }
tcp1() { local port=$1; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; printf "$2" >&3; read -t 3 -r l <&3; printf '%s\n' "$l"; exec 3<&-; }
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(float(sys.argv[3]) if len(sys.argv) > 3 else 2)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode().decode('unicode_escape').encode('latin1'))
try:
    d = s.recv(1000)
    print(repr(d) if len(d) < 20 and not d.isascii() else d.decode('latin1').replace('\r', '\\r').replace('\n', '\\n'))
except Exception as e: print('no reply')
EOF_P
}
dayt() { sed -E 's/^[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9]{2} [0-9:]{8} [0-9]{4}/DAYTIME/'; }
conf <<'E'
127.0.0.1:echo stream tcp nowait root internal
E
srv inetd.conf
waitlisten 7
kill -TERM $SP; { wait $SP; } 2>/dev/null; echo rc=$?
ss -ltn | grep -c ':7 '
EOF_INNER
unshare -rn bash t_inner.sh
## inetd SIGINT exits cleanly [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/:[0-9]{4,5}\b/:PORT/g; s/[0-9]+ ?: ?exit/N: exit/'; }
conf() { cat > inetd.conf; }
srv() { bb inetd -f -e "$@" 2>err.txt & SP=$!; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
tcp() { local port=$1; shift; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; [ -n "$1" ] && printf "$1" >&3; timeout ${2:-1} cat <&3; exec 3<&-; }
tcp1() { local port=$1; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; printf "$2" >&3; read -t 3 -r l <&3; printf '%s\n' "$l"; exec 3<&-; }
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(float(sys.argv[3]) if len(sys.argv) > 3 else 2)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode().decode('unicode_escape').encode('latin1'))
try:
    d = s.recv(1000)
    print(repr(d) if len(d) < 20 and not d.isascii() else d.decode('latin1').replace('\r', '\\r').replace('\n', '\\n'))
except Exception as e: print('no reply')
EOF_P
}
dayt() { sed -E 's/^[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9]{2} [0-9:]{8} [0-9]{4}/DAYTIME/'; }
conf <<'E'
127.0.0.1:echo stream tcp nowait root internal
E
srv inetd.conf
waitlisten 7
kill -INT $SP; { wait $SP; } 2>/dev/null; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## inetd SIGTERM removes unix sockets [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/:[0-9]{4,5}\b/:PORT/g; s/[0-9]+ ?: ?exit/N: exit/'; }
conf() { cat > inetd.conf; }
srv() { bb inetd -f -e "$@" 2>err.txt & SP=$!; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
tcp() { local port=$1; shift; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; [ -n "$1" ] && printf "$1" >&3; timeout ${2:-1} cat <&3; exec 3<&-; }
tcp1() { local port=$1; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; printf "$2" >&3; read -t 3 -r l <&3; printf '%s\n' "$l"; exec 3<&-; }
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(float(sys.argv[3]) if len(sys.argv) > 3 else 2)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode().decode('unicode_escape').encode('latin1'))
try:
    d = s.recv(1000)
    print(repr(d) if len(d) < 20 and not d.isascii() else d.decode('latin1').replace('\r', '\\r').replace('\n', '\\n'))
except Exception as e: print('no reply')
EOF_P
}
dayt() { sed -E 's/^[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9]{2} [0-9:]{8} [0-9]{4}/DAYTIME/'; }
conf <<'E'
./sock stream unix nowait root /bin/echo echo unix
E
srv inetd.conf
for i in $(seq 100); do [ -S sock ] && break; sleep 0.05; done
kill -TERM $SP; { wait $SP; } 2>/dev/null; echo rc=$?
ls sock 2>&1 | head -1
EOF_INNER
unshare -rn bash t_inner.sh
## inetd SIGPIPE is ignored [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/:[0-9]{4,5}\b/:PORT/g; s/[0-9]+ ?: ?exit/N: exit/'; }
conf() { cat > inetd.conf; }
srv() { bb inetd -f -e "$@" 2>err.txt & SP=$!; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
tcp() { local port=$1; shift; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; [ -n "$1" ] && printf "$1" >&3; timeout ${2:-1} cat <&3; exec 3<&-; }
tcp1() { local port=$1; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; printf "$2" >&3; read -t 3 -r l <&3; printf '%s\n' "$l"; exec 3<&-; }
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(float(sys.argv[3]) if len(sys.argv) > 3 else 2)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode().decode('unicode_escape').encode('latin1'))
try:
    d = s.recv(1000)
    print(repr(d) if len(d) < 20 and not d.isascii() else d.decode('latin1').replace('\r', '\\r').replace('\n', '\\n'))
except Exception as e: print('no reply')
EOF_P
}
dayt() { sed -E 's/^[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9]{2} [0-9:]{8} [0-9]{4}/DAYTIME/'; }
conf <<'E'
127.0.0.1:echo stream tcp nowait root internal
E
srv inetd.conf
waitlisten 7
kill -PIPE $SP; sleep 0.2
tcp 7 'ok\n'
stop
EOF_INNER
unshare -rn bash t_inner.sh
## inetd reaps finished children [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/:[0-9]{4,5}\b/:PORT/g; s/[0-9]+ ?: ?exit/N: exit/'; }
conf() { cat > inetd.conf; }
srv() { bb inetd -f -e "$@" 2>err.txt & SP=$!; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
tcp() { local port=$1; shift; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; [ -n "$1" ] && printf "$1" >&3; timeout ${2:-1} cat <&3; exec 3<&-; }
tcp1() { local port=$1; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; printf "$2" >&3; read -t 3 -r l <&3; printf '%s\n' "$l"; exec 3<&-; }
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(float(sys.argv[3]) if len(sys.argv) > 3 else 2)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode().decode('unicode_escape').encode('latin1'))
try:
    d = s.recv(1000)
    print(repr(d) if len(d) < 20 and not d.isascii() else d.decode('latin1').replace('\r', '\\r').replace('\n', '\\n'))
except Exception as e: print('no reply')
EOF_P
}
dayt() { sed -E 's/^[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9]{2} [0-9:]{8} [0-9]{4}/DAYTIME/'; }
conf <<'E'
127.0.0.1:5000 stream tcp nowait root /bin/echo echo ok
E
srv inetd.conf
waitlisten 5000
for i in 1 2 3 4 5; do tcp 5000 >/dev/null; done
sleep 0.5
ps -o stat= --ppid $SP | grep -c Z
stop
EOF_INNER
unshare -rn bash t_inner.sh
## inetd non-root needs a config file [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/:[0-9]{4,5}\b/:PORT/g; s/[0-9]+ ?: ?exit/N: exit/'; }
conf() { cat > inetd.conf; }
srv() { bb inetd -f -e "$@" 2>err.txt & SP=$!; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
tcp() { local port=$1; shift; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; [ -n "$1" ] && printf "$1" >&3; timeout ${2:-1} cat <&3; exec 3<&-; }
tcp1() { local port=$1; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; printf "$2" >&3; read -t 3 -r l <&3; printf '%s\n' "$l"; exec 3<&-; }
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(float(sys.argv[3]) if len(sys.argv) > 3 else 2)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode().decode('unicode_escape').encode('latin1'))
try:
    d = s.recv(1000)
    print(repr(d) if len(d) < 20 and not d.isascii() else d.decode('latin1').replace('\r', '\\r').replace('\n', '\\n'))
except Exception as e: print('no reply')
EOF_P
}
dayt() { sed -E 's/^[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9]{2} [0-9:]{8} [0-9]{4}/DAYTIME/'; }
unshare -U $BB_LINKS/inetd -f -e 2>&1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## inetd non-root services must run as the user [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/:[0-9]{4,5}\b/:PORT/g; s/[0-9]+ ?: ?exit/N: exit/'; }
conf() { cat > inetd.conf; }
srv() { bb inetd -f -e "$@" 2>err.txt & SP=$!; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
tcp() { local port=$1; shift; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; [ -n "$1" ] && printf "$1" >&3; timeout ${2:-1} cat <&3; exec 3<&-; }
tcp1() { local port=$1; exec 3<>/dev/tcp/127.0.0.1/$port || return 1; printf "$2" >&3; read -t 3 -r l <&3; printf '%s\n' "$l"; exec 3<&-; }
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(float(sys.argv[3]) if len(sys.argv) > 3 else 2)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode().decode('unicode_escape').encode('latin1'))
try:
    d = s.recv(1000)
    print(repr(d) if len(d) < 20 and not d.isascii() else d.decode('latin1').replace('\r', '\\r').replace('\n', '\\n'))
except Exception as e: print('no reply')
EOF_P
}
dayt() { sed -E 's/^[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9]{2} [0-9:]{8} [0-9]{4}/DAYTIME/'; }
conf <<'E'
127.0.0.1:5000 stream tcp nowait root /bin/echo echo ok
E
unshare -U $BB_LINKS/inetd -f -e inetd.conf 2>err.txt & SP=$!
waitlisten 5000
tcp 5000
stop
EOF_INNER
unshare -rn bash t_inner.sh
