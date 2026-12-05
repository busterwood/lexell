## sig ping INT prints the statistics [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
pn() { sed -E 's/time=[0-9.]+/time=T/; s#= [0-9.]+/[0-9.]+/[0-9.]+ ms#= MIN/AVG/MAX ms#'; }
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 | sort | tr '\n' ' '; echo "left:"; }
bb ping -c 100 -i 1 127.0.0.1 > out.txt 2>&1 & P=$!
sleep 0.6; kill -INT $P; { wait $P; } 2>/dev/null; echo rc=$?; pn < out.txt; rm -f out.txt; left
EOF_INNER
unshare -rn bash t_inner.sh
## sig ping6 INT prints the statistics [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
pn() { sed -E 's/time=[0-9.]+/time=T/; s#= [0-9.]+/[0-9.]+/[0-9.]+ ms#= MIN/AVG/MAX ms#'; }
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 | sort | tr '\n' ' '; echo "left:"; }
bb ping6 -c 100 -i 1 ::1 > out.txt 2>&1 & P=$!
sleep 0.6; kill -INT $P; { wait $P; } 2>/dev/null; echo rc=$?; pn < out.txt; rm -f out.txt; left
EOF_INNER
unshare -rn bash t_inner.sh
## sig ping TERM kills it [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
pn() { sed -E 's/time=[0-9.]+/time=T/; s#= [0-9.]+/[0-9.]+/[0-9.]+ ms#= MIN/AVG/MAX ms#'; }
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 | sort | tr '\n' ' '; echo "left:"; }
bb ping -c 100 -i 1 127.0.0.1 > out.txt 2>&1 & P=$!
sleep 0.6; kill -TERM $P; { wait $P; } 2>/dev/null; echo rc=$?; pn < out.txt; rm -f out.txt; left
EOF_INNER
unshare -rn bash t_inner.sh
## sig ping HUP kills it [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
pn() { sed -E 's/time=[0-9.]+/time=T/; s#= [0-9.]+/[0-9.]+/[0-9.]+ ms#= MIN/AVG/MAX ms#'; }
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 | sort | tr '\n' ' '; echo "left:"; }
bb ping -c 100 -i 1 127.0.0.1 > out.txt 2>&1 & P=$!
sleep 0.6; kill -HUP $P; { wait $P; } 2>/dev/null; echo rc=$?; pn < out.txt; rm -f out.txt; left
EOF_INNER
unshare -rn bash t_inner.sh
## sig ping INT twice [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
pn() { sed -E 's/time=[0-9.]+/time=T/; s#= [0-9.]+/[0-9.]+/[0-9.]+ ms#= MIN/AVG/MAX ms#'; }
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 | sort | tr '\n' ' '; echo "left:"; }
bb ping -c 100 -i 1 127.0.0.1 > out.txt 2>&1 & P=$!
sleep 0.6; kill -INT $P; kill -INT $P; { wait $P; } 2>/dev/null; echo rc=$?; pn < out.txt; rm -f out.txt; left
EOF_INNER
unshare -rn bash t_inner.sh
## sig ping INT before the first reply loop [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
pn() { sed -E 's/time=[0-9.]+/time=T/; s#= [0-9.]+/[0-9.]+/[0-9.]+ ms#= MIN/AVG/MAX ms#'; }
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 | sort | tr '\n' ' '; echo "left:"; }
bb ping -c 100 -i 1 127.0.0.1 > out.txt 2>&1 & P=$!
kill -INT $P; { wait $P; } 2>/dev/null; echo rc=$?; pn < out.txt | grep -c statistics; rm -f out.txt; left
EOF_INNER
unshare -rn bash t_inner.sh
## sig ping INT with the final wait running [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
pn() { sed -E 's/time=[0-9.]+/time=T/; s#= [0-9.]+/[0-9.]+/[0-9.]+ ms#= MIN/AVG/MAX ms#'; }
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 | sort | tr '\n' ' '; echo "left:"; }
ip link add d0 type dummy; ip addr add 10.9.9.1/24 dev d0; ip link set d0 up
bb ping -c 1 -W 5 10.9.9.2 > out.txt 2>&1 & P=$!
sleep 0.8; kill -INT $P; { wait $P; } 2>/dev/null; echo rc=$?; pn < out.txt; rm -f out.txt; left
EOF_INNER
unshare -rn bash t_inner.sh
## sig ping INT during -w [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
pn() { sed -E 's/time=[0-9.]+/time=T/; s#= [0-9.]+/[0-9.]+/[0-9.]+ ms#= MIN/AVG/MAX ms#'; }
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 | sort | tr '\n' ' '; echo "left:"; }
bb ping -w 20 -i 1 127.0.0.1 > out.txt 2>&1 & P=$!
sleep 0.6; kill -INT $P; { wait $P; } 2>/dev/null; echo rc=$?; pn < out.txt; rm -f out.txt; left
EOF_INNER
unshare -rn bash t_inner.sh
## sig ping INT with -q [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
pn() { sed -E 's/time=[0-9.]+/time=T/; s#= [0-9.]+/[0-9.]+/[0-9.]+ ms#= MIN/AVG/MAX ms#'; }
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 | sort | tr '\n' ' '; echo "left:"; }
bb ping -q -c 100 -i 1 127.0.0.1 > out.txt 2>&1 & P=$!
sleep 0.6; kill -INT $P; { wait $P; } 2>/dev/null; echo rc=$?; pn < out.txt; rm -f out.txt; left
EOF_INNER
unshare -rn bash t_inner.sh
## sig ping flood INT [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
pn() { sed -E 's/time=[0-9.]+/time=T/; s#= [0-9.]+/[0-9.]+/[0-9.]+ ms#= MIN/AVG/MAX ms#'; }
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 | sort | tr '\n' ' '; echo "left:"; }
bb ping -A -c 100000 127.0.0.1 > out.txt 2>&1 & P=$!
sleep 0.5; kill -INT $P; { wait $P; } 2>/dev/null; echo rc=$?; pn < out.txt | grep -c 'ping statistics'; rm -f out.txt; left
EOF_INNER
unshare -rn bash t_inner.sh
## sig nc -l TERM while accepting [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
pn() { sed -E 's/time=[0-9.]+/time=T/; s#= [0-9.]+/[0-9.]+/[0-9.]+ ms#= MIN/AVG/MAX ms#'; }
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 | sort | tr '\n' ' '; echo "left:"; }
ulimit -c 0
bb nc -l -p 5000 > out.txt 2>&1 & P=$!
sleep 0.6
kill -TERM $P; { wait $P; } 2>/dev/null; echo rc=$?; cat out.txt; rm -f out.txt; left
EOF_INNER
unshare -rn bash t_inner.sh
## sig nc -l INT while accepting [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
pn() { sed -E 's/time=[0-9.]+/time=T/; s#= [0-9.]+/[0-9.]+/[0-9.]+ ms#= MIN/AVG/MAX ms#'; }
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 | sort | tr '\n' ' '; echo "left:"; }
ulimit -c 0
bb nc -l -p 5000 > out.txt 2>&1 & P=$!
sleep 0.6
kill -INT $P; { wait $P; } 2>/dev/null; echo rc=$?; cat out.txt; rm -f out.txt; left
EOF_INNER
unshare -rn bash t_inner.sh
## sig nc -l QUIT while accepting [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
pn() { sed -E 's/time=[0-9.]+/time=T/; s#= [0-9.]+/[0-9.]+/[0-9.]+ ms#= MIN/AVG/MAX ms#'; }
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 | sort | tr '\n' ' '; echo "left:"; }
ulimit -c 0
bb nc -l -p 5000 > out.txt 2>&1 & P=$!
sleep 0.6
kill -QUIT $P; { wait $P; } 2>/dev/null; echo rc=$?; cat out.txt; rm -f out.txt; left
EOF_INNER
unshare -rn bash t_inner.sh
## sig nc -l HUP while accepting [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
pn() { sed -E 's/time=[0-9.]+/time=T/; s#= [0-9.]+/[0-9.]+/[0-9.]+ ms#= MIN/AVG/MAX ms#'; }
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 | sort | tr '\n' ' '; echo "left:"; }
ulimit -c 0
bb nc -l -p 5000 > out.txt 2>&1 & P=$!
sleep 0.6
kill -HUP $P; { wait $P; } 2>/dev/null; echo rc=$?; cat out.txt; rm -f out.txt; left
EOF_INNER
unshare -rn bash t_inner.sh
## sig nc -l USR1 while accepting [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
pn() { sed -E 's/time=[0-9.]+/time=T/; s#= [0-9.]+/[0-9.]+/[0-9.]+ ms#= MIN/AVG/MAX ms#'; }
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 | sort | tr '\n' ' '; echo "left:"; }
ulimit -c 0
bb nc -l -p 5000 > out.txt 2>&1 & P=$!
sleep 0.6
kill -USR1 $P; { wait $P; } 2>/dev/null; echo rc=$?; cat out.txt; rm -f out.txt; left
EOF_INNER
unshare -rn bash t_inner.sh
## sig nc -lv TERM prints the counts [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
pn() { sed -E 's/time=[0-9.]+/time=T/; s#= [0-9.]+/[0-9.]+/[0-9.]+ ms#= MIN/AVG/MAX ms#'; }
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 | sort | tr '\n' ' '; echo "left:"; }
ulimit -c 0
bb nc -lvv -p 5000 > out.txt 2>&1 & P=$!
sleep 0.6
kill -TERM $P; { wait $P; } 2>/dev/null; echo rc=$?; cat out.txt; rm -f out.txt; left
EOF_INNER
unshare -rn bash t_inner.sh
## sig nc connected TERM [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
pn() { sed -E 's/time=[0-9.]+/time=T/; s#= [0-9.]+/[0-9.]+/[0-9.]+ ms#= MIN/AVG/MAX ms#'; }
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 | sort | tr '\n' ' '; echo "left:"; }
ulimit -c 0
cat > srv.py <<'EOF_S'
import socket, sys, time
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(('127.0.0.1', 5000)); s.listen(1)
c, _ = s.accept(); time.sleep(float(sys.argv[1]) if len(sys.argv) > 1 else 5)
EOF_S
python3 srv.py 10 & sleep 0.5
bb nc 127.0.0.1 5000 > out.txt 2>&1 & P=$!
sleep 0.6
kill -TERM $P; { wait $P; } 2>/dev/null; echo rc=$?; cat out.txt; rm -f out.txt; left
EOF_INNER
unshare -rn bash t_inner.sh
## sig nc connected INT with -vv [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
pn() { sed -E 's/time=[0-9.]+/time=T/; s#= [0-9.]+/[0-9.]+/[0-9.]+ ms#= MIN/AVG/MAX ms#'; }
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 | sort | tr '\n' ' '; echo "left:"; }
ulimit -c 0
cat > srv.py <<'EOF_S'
import socket, sys, time
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(('127.0.0.1', 5000)); s.listen(1)
c, _ = s.accept(); time.sleep(float(sys.argv[1]) if len(sys.argv) > 1 else 5)
EOF_S
python3 srv.py 10 & sleep 0.5
bb nc -vv 127.0.0.1 5000 > out.txt 2>&1 & P=$!
sleep 0.6
kill -INT $P; { wait $P; } 2>/dev/null; echo rc=$?; cat out.txt; rm -f out.txt; left
EOF_INNER
unshare -rn bash t_inner.sh
## sig nc -w INT while waiting [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
pn() { sed -E 's/time=[0-9.]+/time=T/; s#= [0-9.]+/[0-9.]+/[0-9.]+ ms#= MIN/AVG/MAX ms#'; }
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 | sort | tr '\n' ' '; echo "left:"; }
ulimit -c 0
bb nc -w 20 -l -p 5000 > out.txt 2>&1 & P=$!
sleep 0.6
kill -INT $P; { wait $P; } 2>/dev/null; echo rc=$?; cat out.txt; rm -f out.txt; left
EOF_INNER
unshare -rn bash t_inner.sh
## sig nc -i INT during the interval [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
pn() { sed -E 's/time=[0-9.]+/time=T/; s#= [0-9.]+/[0-9.]+/[0-9.]+ ms#= MIN/AVG/MAX ms#'; }
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 | sort | tr '\n' ' '; echo "left:"; }
ulimit -c 0
cat > srv.py <<'EOF_S'
import socket, sys, time
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(('127.0.0.1', 5000)); s.listen(1)
c, _ = s.accept(); time.sleep(float(sys.argv[1]) if len(sys.argv) > 1 else 5)
EOF_S
python3 srv.py 10 & sleep 0.5
(seq 1 100 | bb nc -i 2 127.0.0.1 5000) > out.txt 2>&1 & P=$!
sleep 0.6
kill -INT $P; { wait $P; } 2>/dev/null; echo rc=$?; cat out.txt; rm -f out.txt; left
EOF_INNER
unshare -rn bash t_inner.sh
## sig nc -u -l TERM [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
pn() { sed -E 's/time=[0-9.]+/time=T/; s#= [0-9.]+/[0-9.]+/[0-9.]+ ms#= MIN/AVG/MAX ms#'; }
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 | sort | tr '\n' ' '; echo "left:"; }
ulimit -c 0
bb nc -u -l -p 5000 > out.txt 2>&1 & P=$!
sleep 0.6
kill -TERM $P; { wait $P; } 2>/dev/null; echo rc=$?; cat out.txt; rm -f out.txt; left
EOF_INNER
unshare -rn bash t_inner.sh
## sig nc -l -e cat serves and exits cleanly [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
pn() { sed -E 's/time=[0-9.]+/time=T/; s#= [0-9.]+/[0-9.]+/[0-9.]+ ms#= MIN/AVG/MAX ms#'; }
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 | sort | tr '\n' ' '; echo "left:"; }
bb nc -l -p 5000 -e /bin/cat & P=$!
waitlisten 5000
printf 'hello\n' | bb nc -w 1 127.0.0.1 5000; { wait $P; } 2>/dev/null; echo rc=$?; left
EOF_INNER
unshare -rn bash t_inner.sh
## sig nc -ll -e cat leaves no zombies [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
pn() { sed -E 's/time=[0-9.]+/time=T/; s#= [0-9.]+/[0-9.]+/[0-9.]+ ms#= MIN/AVG/MAX ms#'; }
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 | sort | tr '\n' ' '; echo "left:"; }
bb nc -ll -p 5000 -e /bin/cat & P=$!
waitlisten 5000
for i in 1 2 3; do printf 'x\n' | bb nc -w 1 127.0.0.1 5000; done
sleep 0.3
ps --ppid $P -o stat= | grep -c Z
kill -TERM $P; { wait $P; } 2>/dev/null; echo rc=$?; left
EOF_INNER
unshare -rn bash t_inner.sh
## sig nc -ll -e TERM leaves the running child [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
pn() { sed -E 's/time=[0-9.]+/time=T/; s#= [0-9.]+/[0-9.]+/[0-9.]+ ms#= MIN/AVG/MAX ms#'; }
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 | sort | tr '\n' ' '; echo "left:"; }
bb nc -ll -p 5000 -e /bin/sleep 3 & P=$!
waitlisten 5000
(bb nc -w 1 127.0.0.1 5000 </dev/null >/dev/null &) ; sleep 0.5
kill -TERM $P; { wait $P; } 2>/dev/null; echo rc=$?; left; sleep 3
EOF_INNER
unshare -rn bash t_inner.sh
## sig ftpd TERM while a session is idle [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
pn() { sed -E 's/time=[0-9.]+/time=T/; s#= [0-9.]+/[0-9.]+/[0-9.]+ ms#= MIN/AVG/MAX ms#'; }
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 | sort | tr '\n' ' '; echo "left:"; }
mkdir srv; printf 'hello\n' > srv/a.txt; head -c 30000000 /dev/zero > srv/big.bin
bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd -A . > out.txt 2>&1 & P=$!
waitlisten 2121
python3 - <<'EOF_P' &
import socket, sys, time, re
s = socket.create_connection(('127.0.0.1', 2121)); s.settimeout(8)
def rd():
    b = b''
    while not b.endswith(b'\r\n'):
        d = s.recv(1000)
        if not d: return b + b'<EOF>'
        b += d
    return b
print(rd()); s.sendall(b'NOOP\r\n'); print(rd()); time.sleep(3)
EOF_P
C=$!
sleep 1
K=$(ps --ppid $P -o pid= | head -1 | tr -d ' ')
kill -TERM $K; sleep 0.5; kill -TERM $P; { wait $P; } 2>/dev/null; echo rc=$?
wait $C; cat out.txt | sed -E 's/[0-9]+/N/g'; rm -f out.txt;  left
EOF_INNER
unshare -rn bash t_inner.sh
## sig ftpd INT while a session is idle [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
pn() { sed -E 's/time=[0-9.]+/time=T/; s#= [0-9.]+/[0-9.]+/[0-9.]+ ms#= MIN/AVG/MAX ms#'; }
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 | sort | tr '\n' ' '; echo "left:"; }
mkdir srv; printf 'hello\n' > srv/a.txt; head -c 30000000 /dev/zero > srv/big.bin
bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd -A . > out.txt 2>&1 & P=$!
waitlisten 2121
python3 - <<'EOF_P' &
import socket, sys, time, re
s = socket.create_connection(('127.0.0.1', 2121)); s.settimeout(8)
def rd():
    b = b''
    while not b.endswith(b'\r\n'):
        d = s.recv(1000)
        if not d: return b + b'<EOF>'
        b += d
    return b
print(rd()); s.sendall(b'NOOP\r\n'); print(rd()); time.sleep(3)
EOF_P
C=$!
sleep 1
K=$(ps --ppid $P -o pid= | head -1 | tr -d ' ')
kill -INT $K; sleep 0.5; kill -TERM $P; { wait $P; } 2>/dev/null; echo rc=$?
wait $C; cat out.txt | sed -E 's/[0-9]+/N/g'; rm -f out.txt;  left
EOF_INNER
unshare -rn bash t_inner.sh
## sig ftpd HUP while a session is idle [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
pn() { sed -E 's/time=[0-9.]+/time=T/; s#= [0-9.]+/[0-9.]+/[0-9.]+ ms#= MIN/AVG/MAX ms#'; }
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 | sort | tr '\n' ' '; echo "left:"; }
mkdir srv; printf 'hello\n' > srv/a.txt; head -c 30000000 /dev/zero > srv/big.bin
bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd -A . > out.txt 2>&1 & P=$!
waitlisten 2121
python3 - <<'EOF_P' &
import socket, sys, time, re
s = socket.create_connection(('127.0.0.1', 2121)); s.settimeout(8)
def rd():
    b = b''
    while not b.endswith(b'\r\n'):
        d = s.recv(1000)
        if not d: return b + b'<EOF>'
        b += d
    return b
print(rd()); s.sendall(b'NOOP\r\n'); print(rd()); time.sleep(3)
EOF_P
C=$!
sleep 1
K=$(ps --ppid $P -o pid= | head -1 | tr -d ' ')
kill -HUP $K; sleep 0.5; kill -TERM $P; { wait $P; } 2>/dev/null; echo rc=$?
wait $C; cat out.txt | sed -E 's/[0-9]+/N/g'; rm -f out.txt;  left
EOF_INNER
unshare -rn bash t_inner.sh
## sig ftpd USR1 default action [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
pn() { sed -E 's/time=[0-9.]+/time=T/; s#= [0-9.]+/[0-9.]+/[0-9.]+ ms#= MIN/AVG/MAX ms#'; }
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 | sort | tr '\n' ' '; echo "left:"; }
mkdir srv; printf 'hello\n' > srv/a.txt; head -c 30000000 /dev/zero > srv/big.bin
bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd -A -t 2 . > out.txt 2>&1 & P=$!
waitlisten 2121
python3 - <<'EOF_P' &
import socket, sys, time, re
s = socket.create_connection(('127.0.0.1', 2121)); s.settimeout(8)
def rd():
    b = b''
    while not b.endswith(b'\r\n'):
        d = s.recv(1000)
        if not d: return b + b'<EOF>'
        b += d
    return b
print(rd()); time.sleep(3); print(rd())
EOF_P
C=$!
sleep 1
K=$(ps --ppid $P -o pid= | head -1 | tr -d ' ')
kill -USR1 $K; sleep 0.5; kill -TERM $P; { wait $P; } 2>/dev/null; echo rc=$?
wait $C; cat out.txt | sed -E 's/[0-9]+/N/g'; rm -f out.txt;  left
EOF_INNER
unshare -rn bash t_inner.sh
