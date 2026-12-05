## tcpsvd echoes with cat [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
srv tcpsvd 127.0.0.1 5000 cat
cli 5000 'hello\n'
stop
EOF_INNER
unshare -rn bash t_inner.sh
## tcpsvd sets the environment [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
srv tcpsvd 127.0.0.1 5000 sh -c "$ENVS"
cli 5000 | sed -E 's/:[0-9]{4,5}$/:PORT/'
stop
EOF_INNER
unshare -rn bash t_inner.sh
## tcpsvd -E sets no environment [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
srv tcpsvd -E 127.0.0.1 5000 sh -c "$ENVS; echo done"
cli 5000
stop
EOF_INNER
unshare -rn bash t_inner.sh
## tcpsvd -v prints the lifecycle [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
srv tcpsvd -v 127.0.0.1 5000 echo hi
cli 5000
waitend 1
stop
EOF_INNER
unshare -rn bash t_inner.sh
## tcpsvd -vv is the same as -v [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
srv tcpsvd -vv 127.0.0.1 5000 echo hi
cli 5000
waitend 1
stop
EOF_INNER
unshare -rn bash t_inner.sh
## tcpsvd -v with -E [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
srv tcpsvd -vE 127.0.0.1 5000 echo hi
cli 5000
waitend 1
stop
EOF_INNER
unshare -rn bash t_inner.sh
## tcpsvd -v with a concurrency limit shows the status [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
srv tcpsvd -v -c 3 127.0.0.1 5000 echo hi
cli 5000
waitend 1
stop
EOF_INNER
unshare -rn bash t_inner.sh
## tcpsvd -c 1 shows no status [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
srv tcpsvd -v -c 1 127.0.0.1 5000 echo hi
cli 5000
waitend 1
stop
EOF_INNER
unshare -rn bash t_inner.sh
## tcpsvd -c 1 serves clients one at a time [timeout=30]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
srv tcpsvd -v -c 1 127.0.0.1 5000 sh -c 'echo start; sleep 0.5; echo stop'
(cli 5000 > c1.txt) &
sleep 0.2
(cli 5000 > c2.txt) &
wait %2 %3
cat c1.txt c2.txt
waitend 2
stop
EOF_INNER
unshare -rn bash t_inner.sh
## tcpsvd -C limits connections per host and sends the message [timeout=30]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
srv tcpsvd -v -C 1:Busy 127.0.0.1 5000 sh -c 'echo ok; sleep 1'
(cli 5000 > c1.txt) &
sleep 0.3
cli 5000
wait %2
cat c1.txt
waitend 1
stop
EOF_INNER
unshare -rn bash t_inner.sh
## tcpsvd -C limit without a message closes silently [timeout=30]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
srv tcpsvd -v -C 1 127.0.0.1 5000 sh -c 'echo ok; sleep 1'
(cli 5000 > c1.txt) &
sleep 0.3
cli 5000
echo second-done
wait %2
cat c1.txt
waitend 1
stop
EOF_INNER
unshare -rn bash t_inner.sh
## tcpsvd -C 2 sets TCPCONCURRENCY [timeout=30]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
srv tcpsvd -C 2 127.0.0.1 5000 sh -c "$ENVS; sleep 0.5"
(cli 5000 > c1.txt) &
sleep 0.2
cli 5000 | grep CONCURRENCY
wait
grep CONCURRENCY c1.txt
stop
EOF_INNER
unshare -rn bash t_inner.sh
## tcpsvd -C bigger than -c is clamped [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
srv tcpsvd -v -c 1 -C 5 127.0.0.1 5000 echo hi
cli 5000
waitend 1
stop
EOF_INNER
unshare -rn bash t_inner.sh
## tcpsvd -C with only a message [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
srv tcpsvd -v -C :hey 127.0.0.1 5000 echo hi
cli 5000
waitend 1
stop
EOF_INNER
unshare -rn bash t_inner.sh
## tcpsvd -C bad suffix shows the usage [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
bb tcpsvd -C 1x 127.0.0.1 5000 cat; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## tcpsvd -C message with colons [timeout=30]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
srv tcpsvd -v -C 1:a:b 127.0.0.1 5000 sh -c 'sleep 1'
(cli 5000 > c1.txt) &
sleep 0.3
cli 5000
wait %2
stop
EOF_INNER
unshare -rn bash t_inner.sh
## tcpsvd -h looks up hostnames [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
srv tcpsvd -vh 127.0.0.1 5000 sh -c "$ENVS"
cli 5000 | sed -E 's/:[0-9]{4,5}$/:PORT/'
waitend 1
stop
EOF_INNER
unshare -rn bash t_inner.sh
## tcpsvd -l sets the local hostname [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
srv tcpsvd -vh -l myname 127.0.0.1 5000 sh -c "$ENVS"
cli 5000 | sed -E 's/:[0-9]{4,5}$/:PORT/'
waitend 1
stop
EOF_INNER
unshare -rn bash t_inner.sh
## tcpsvd -p implies -h [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
srv tcpsvd -vp 127.0.0.1 5000 sh -c "$ENVS"
cli 5000 | sed -E 's/:[0-9]{4,5}$/:PORT/'
waitend 1
stop
EOF_INNER
unshare -rn bash t_inner.sh
## tcpsvd -l without -h is accepted [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
srv tcpsvd -l myname 127.0.0.1 5000 echo hi
cli 5000
stop
EOF_INNER
unshare -rn bash t_inner.sh
## tcpsvd ignores -i -x -t [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
srv tcpsvd -t 5 -i /nonexistent 127.0.0.1 5000 echo hi
cli 5000
stop
EOF_INNER
unshare -rn bash t_inner.sh
## tcpsvd -x is ignored [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
srv tcpsvd -x /nonexistent 127.0.0.1 5000 echo hi
cli 5000
stop
EOF_INNER
unshare -rn bash t_inner.sh
## tcpsvd -i and -x together are rejected [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
bb tcpsvd -i a -i b 127.0.0.1 5000 cat; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## tcpsvd -b backlog [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
srv tcpsvd -b 5 127.0.0.1 5000 echo hi
cli 5000
stop
EOF_INNER
unshare -rn bash t_inner.sh
## tcpsvd -b bad [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
bb tcpsvd -b x 127.0.0.1 5000 cat; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## tcpsvd -c bad [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
bb tcpsvd -c x 127.0.0.1 5000 cat; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## tcpsvd -u root [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
srv tcpsvd -v -u 0 127.0.0.1 5000 id -u
cli 5000
waitend 1
stop
EOF_INNER
unshare -rn bash t_inner.sh
## tcpsvd -u user and group by name [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
srv tcpsvd -v -u root:root 127.0.0.1 5000 id -u
cli 5000
waitend 1
stop
EOF_INNER
unshare -rn bash t_inner.sh
## tcpsvd -u unknown user [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
bb tcpsvd -u nosuchuser 127.0.0.1 5000 cat; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## tcpsvd drops privileges to nobody [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
srv tcpsvd -v -u 65534:65534 127.0.0.1 5000 id -u
cli 5000
waitend 1
stop
EOF_INNER
unshare -rn bash t_inner.sh
## tcpsvd host 0 is any address [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
srv tcpsvd -v 0 5000 echo hi
cli 5000
waitend 1
stop
EOF_INNER
unshare -rn bash t_inner.sh
## tcpsvd empty host is any address [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
srv tcpsvd -v '' 5000 echo hi
cli 5000
waitend 1
stop
EOF_INNER
unshare -rn bash t_inner.sh
## tcpsvd 0.0.0.0 [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
srv tcpsvd -v 0.0.0.0 5000 echo hi
cli 5000
waitend 1
stop
EOF_INNER
unshare -rn bash t_inner.sh
## tcpsvd ipv6 address [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
ip -6 addr show lo | grep -q ::1 || true
bb tcpsvd -v ::1 5000 echo hi 2>err.txt & SP=$!
for i in $(seq 100); do ss -ltn | grep -q '\]:5000' && break; sleep 0.05; done
exec 3<>/dev/tcp/::1/5000; cat <&3; exec 3<&-
waitend 1
stop
EOF_INNER
unshare -rn bash t_inner.sh
## tcpsvd ipv6 environment [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
bb tcpsvd ::1 5000 sh -c "$ENVS" 2>err.txt & SP=$!
for i in $(seq 100); do ss -ltn | grep -q '\]:5000' && break; sleep 0.05; done
exec 3<>/dev/tcp/::1/5000; cat <&3 | sed -E 's/:[0-9]{4,5}$/:PORT/'; exec 3<&-
stop
EOF_INNER
unshare -rn bash t_inner.sh
## tcpsvd hostname as host [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
srv tcpsvd -v localhost 5000 echo hi
cli 5000
waitend 1
stop
EOF_INNER
unshare -rn bash t_inner.sh
## tcpsvd bad host [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
bb tcpsvd nosuch.invalid 5000 cat; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## tcpsvd bad port [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
bb tcpsvd 127.0.0.1 99999 cat; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## tcpsvd unknown service name [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
bb tcpsvd 127.0.0.1 nosuchservice cat; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## tcpsvd named port [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
bb tcpsvd 127.0.0.1 http cat 2>err.txt & SP=$!
waitlisten 80
stop
EOF_INNER
unshare -rn bash t_inner.sh
## tcpsvd address in use [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
srv tcpsvd 127.0.0.1 5000 cat
bb tcpsvd 127.0.0.1 5000 cat; echo rc=$?
stop
EOF_INNER
unshare -rn bash t_inner.sh
## tcpsvd no arguments [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
bb tcpsvd; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## tcpsvd two arguments [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
bb tcpsvd 127.0.0.1 5000; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## tcpsvd bad option [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
bb tcpsvd -z 127.0.0.1 5000 cat; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## tcpsvd options after the program are its arguments [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
srv tcpsvd 127.0.0.1 5000 echo -c 3 -v
cli 5000
stop
EOF_INNER
unshare -rn bash t_inner.sh
## tcpsvd program not found [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
srv tcpsvd -v 127.0.0.1 5000 /nonexistent/prog
cli 5000
waitend 1
stop
EOF_INNER
unshare -rn bash t_inner.sh
## tcpsvd program exits with a status [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
srv tcpsvd -v 127.0.0.1 5000 sh -c 'exit 3'
cli 5000
waitend 1
stop
EOF_INNER
unshare -rn bash t_inner.sh
## tcpsvd program killed by a signal [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
srv tcpsvd -v 127.0.0.1 5000 sh -c 'kill -9 $$'
cli 5000
waitend 1
stop
EOF_INNER
unshare -rn bash t_inner.sh
## tcpsvd program killed by SIGTERM [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
srv tcpsvd -v 127.0.0.1 5000 sh -c 'kill -15 $$'
cli 5000
waitend 1
stop
EOF_INNER
unshare -rn bash t_inner.sh
## tcpsvd stdin and stdout are the socket [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
srv tcpsvd 127.0.0.1 5000 sh -c 'read a; echo "got $a"; read b; echo "got $b"'
cli 5000 'one\ntwo\n'
stop
EOF_INNER
unshare -rn bash t_inner.sh
## tcpsvd stderr stays the server's [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
srv tcpsvd 127.0.0.1 5000 sh -c 'echo to-err >&2; echo to-sock'
cli 5000
sleep 0.3
stop
EOF_INNER
unshare -rn bash t_inner.sh
## tcpsvd handles parallel clients [timeout=30]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
srv tcpsvd -v 127.0.0.1 5000 sh -c 'sleep 0.3; echo hi'
for i in 1 2 3; do (cli 5000 > c$i.txt) & done
wait %2 %3 %4
cat c1.txt c2.txt c3.txt
waitend 3
stop | grep -c ' end '
EOF_INNER
unshare -rn bash t_inner.sh
## tcpsvd many sequential connections [timeout=30]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
srv tcpsvd -v -c 5 127.0.0.1 5000 echo hi
for i in 1 2 3 4 5 6 7 8; do cli 5000; done | sort | uniq -c
waitend 8
stop | grep -c ' end '
EOF_INNER
unshare -rn bash t_inner.sh
## tcpsvd closes fd 0 so the peer sees the program close [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
srv tcpsvd 127.0.0.1 5000 sh -c 'exec 0<&-; exec 1>&-; sleep 0.2; exit 0'
cli 5000
echo closed
stop
EOF_INNER
unshare -rn bash t_inner.sh
## tcpsvd SIGINT [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
srv tcpsvd -v 127.0.0.1 5000 cat
kill -INT $SP; wait $SP; echo srv-rc=$?; en < err.txt; rm -f err.txt
EOF_INNER
unshare -rn bash t_inner.sh
## tcpsvd SIGHUP [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
srv tcpsvd -v 127.0.0.1 5000 cat
kill -HUP $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt
EOF_INNER
unshare -rn bash t_inner.sh
## tcpsvd SIGUSR1 [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
srv tcpsvd -v 127.0.0.1 5000 cat
kill -USR1 $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt
EOF_INNER
unshare -rn bash t_inner.sh
## tcpsvd SIGQUIT [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
srv tcpsvd 127.0.0.1 5000 cat
kill -QUIT $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt
EOF_INNER
unshare -rn bash t_inner.sh
## tcpsvd SIGPIPE is ignored [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
srv tcpsvd -v 127.0.0.1 5000 cat
kill -PIPE $SP; sleep 0.2; exec 3<>/dev/tcp/127.0.0.1/5000; printf 'still\n' >&3; read -t 2 l <&3; echo "$l"; exec 3<&-
stop
EOF_INNER
unshare -rn bash t_inner.sh
## tcpsvd SIGTERM without -v is quiet [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
srv tcpsvd 127.0.0.1 5000 cat
stop
EOF_INNER
unshare -rn bash t_inner.sh
## tcpsvd SIGTERM while a child runs [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
srv tcpsvd -v 127.0.0.1 5000 sh -c 'sleep 1'
(cli 5000 > /dev/null) &
sleep 0.3
stop
wait
EOF_INNER
unshare -rn bash t_inner.sh
## tcpsvd exports PROTO to the program [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
srv tcpsvd 127.0.0.1 5000 sh -c 'echo $PROTO $TCPREMOTEADDR' 
cli 5000 | sed -E 's/:[0-9]{4,5}$/:PORT/'
stop
EOF_INNER
unshare -rn bash t_inner.sh
## tcpsvd remote address has a port without -C [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
srv tcpsvd 127.0.0.1 5000 sh -c 'echo $TCPREMOTEADDR'
cli 5000 | sed -E 's/:[0-9]{4,5}$/:PORT/'
stop
EOF_INNER
unshare -rn bash t_inner.sh
## tcpsvd the program gets the locally connected address [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
ip addr add 10.5.5.5/24 dev lo
srv tcpsvd 0 5000 sh -c 'echo $TCPLOCALADDR'
exec 3<>/dev/tcp/10.5.5.5/5000; cat <&3 | sed -E 's/:5000//'; exec 3<&-
stop
EOF_INNER
unshare -rn bash t_inner.sh
## tcpsvd keeps the arguments of the program [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
srv tcpsvd 127.0.0.1 5000 printf '%s|%s\n' a 'b c'
cli 5000
stop
EOF_INNER
unshare -rn bash t_inner.sh
## tcpsvd -C 1 slot is reused after the child exits [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
srv tcpsvd -v -C 1 127.0.0.1 5000 echo hi
cli 5000
waitend 1
cli 5000
waitend 2
cli 5000
waitend 3
stop | grep -c concurrency
EOF_INNER
unshare -rn bash t_inner.sh
## tcpsvd with the listening socket closed in the child [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
srv tcpsvd 127.0.0.1 5000 sh -c 'ls /proc/$$/fd | wc -l'
cli 5000
stop
EOF_INNER
unshare -rn bash t_inner.sh
## tcpsvd the program sees only fds 0 1 2 [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
srv tcpsvd 127.0.0.1 5000 sh -c 'ls /proc/$$/fd | tr "\n" " "'
cli 5000
echo
stop
EOF_INNER
unshare -rn bash t_inner.sh
## tcpsvd exit status of the server after an error in bind [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
bb tcpsvd 192.0.2.1 5000 cat; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## udpsvd answers a datagram [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(3)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode())
try: print(s.recv(100).decode().strip())
except Exception as e: print('no reply')
EOF_P
}
srv udpsvd 127.0.0.1 5000 python3 -c "import os; d=os.read(0,100); os.write(1,b'echo:'+d)"
udp 5000 hello
stop
EOF_INNER
unshare -rn bash t_inner.sh
## udpsvd sets the environment [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(3)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode())
try: print(s.recv(100).decode().strip())
except Exception as e: print('no reply')
EOF_P
}
srv udpsvd 127.0.0.1 5000 sh -c "read x; $ENVS | tr '\n' ' ' >&2; echo got"
udp 5000 'hi\n'
sleep 0.3
stop | sed -E 's/:[0-9]{4,5}/:PORT/g'
EOF_INNER
unshare -rn bash t_inner.sh
## udpsvd -E sets no environment [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(3)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode())
try: print(s.recv(100).decode().strip())
except Exception as e: print('no reply')
EOF_P
}
srv udpsvd -E 127.0.0.1 5000 sh -c "read x; $ENVS | wc -l >&2; echo got"
udp 5000 'hi\n'
sleep 0.3
stop
EOF_INNER
unshare -rn bash t_inner.sh
## udpsvd -v prints the lifecycle [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(3)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode())
try: print(s.recv(100).decode().strip())
except Exception as e: print('no reply')
EOF_P
}
srv udpsvd -v 127.0.0.1 5000 python3 -c "import os; d=os.read(0,100); os.write(1,b'echo:'+d)"
udp 5000 hello
waitend 1
stop
EOF_INNER
unshare -rn bash t_inner.sh
## udpsvd -v -c 1 [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(3)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode())
try: print(s.recv(100).decode().strip())
except Exception as e: print('no reply')
EOF_P
}
srv udpsvd -v -c 1 127.0.0.1 5000 python3 -c "import os; d=os.read(0,100); os.write(1,b'echo:'+d)"
udp 5000 hello
waitend 1
stop
EOF_INNER
unshare -rn bash t_inner.sh
## udpsvd ignores -C [timeout=30]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(3)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode())
try: print(s.recv(100).decode().strip())
except Exception as e: print('no reply')
EOF_P
}
srv udpsvd -v -C 1:no 127.0.0.1 5000 python3 -c "import os,time; d=os.read(0,100); os.write(1,b'echo:'+d); time.sleep(0.5)"
udp 5000 a
udp 5000 b
waitend 2
stop
EOF_INNER
unshare -rn bash t_inner.sh
## udpsvd handles several datagrams [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(3)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode())
try: print(s.recv(100).decode().strip())
except Exception as e: print('no reply')
EOF_P
}
srv udpsvd -v 127.0.0.1 5000 python3 -c "import os; d=os.read(0,100); os.write(1,b'echo:'+d)"
for i in 1 2 3; do udp 5000 m$i; done
waitend 3
stop
EOF_INNER
unshare -rn bash t_inner.sh
## udpsvd -h hostnames [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(3)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode())
try: print(s.recv(100).decode().strip())
except Exception as e: print('no reply')
EOF_P
}
srv udpsvd -vh -l myname 127.0.0.1 5000 python3 -c "import os; d=os.read(0,100); os.write(1,b'echo:'+d)"
udp 5000 hello
waitend 1
stop
EOF_INNER
unshare -rn bash t_inner.sh
## udpsvd bad host [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
bb udpsvd nosuch.invalid 5000 cat; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## udpsvd no arguments [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
bb udpsvd; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## udpsvd two arguments [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
bb udpsvd 127.0.0.1 5000; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## udpsvd address in use [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
srv udpsvd 127.0.0.1 5000 cat
bb udpsvd 127.0.0.1 5000 cat; echo rc=$?
stop
EOF_INNER
unshare -rn bash t_inner.sh
## udpsvd program not found [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(3)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode())
try: print(s.recv(100).decode().strip())
except Exception as e: print('no reply')
EOF_P
}
srv udpsvd -v 127.0.0.1 5000 /nonexistent/prog
udp 5000 hi
waitend 1
stop
EOF_INNER
unshare -rn bash t_inner.sh
## udpsvd SIGTERM [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(3)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode())
try: print(s.recv(100).decode().strip())
except Exception as e: print('no reply')
EOF_P
}
srv udpsvd -v 127.0.0.1 5000 cat
stop
EOF_INNER
unshare -rn bash t_inner.sh
## udpsvd local address is the one that was addressed [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(3)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode())
try: print(s.recv(100).decode().strip())
except Exception as e: print('no reply')
EOF_P
}
ip addr add 10.5.5.5/24 dev lo
srv udpsvd 0 5000 sh -c 'read x; echo "$UDPLOCALADDR"'
python3 - <<'EOF_Q'
import socket
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(3)
s.connect(('10.5.5.5', 5000)); s.send(b'x\n')
try: print(s.recv(100).decode().strip())
except Exception: print('no reply')
EOF_Q
stop
EOF_INNER
unshare -rn bash t_inner.sh
## udpsvd ipv6 [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
bb udpsvd -v ::1 5000 sh -c 'read x; echo "got $x"' 2>err.txt & SP=$!
for i in $(seq 100); do ss -lun | grep -q '\]:5000' && break; sleep 0.05; done
python3 - <<'EOF_Q'
import socket
s = socket.socket(socket.AF_INET6, socket.SOCK_DGRAM); s.settimeout(3)
s.connect(('::1', 5000)); s.send(b'x\n')
try: print(s.recv(100).decode().strip())
except Exception: print('no reply')
EOF_Q
waitend 1
stop
EOF_INNER
unshare -rn bash t_inner.sh
## tcpsvd TERM with a client running leaves the client [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
ulimit -c 0
srv tcpsvd -v 127.0.0.1 5000 sh -c 'sleep 1; echo done'
(cli 5000 > c1.txt) &
sleep 0.4
kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?
wait %2; cat c1.txt; en < err.txt; rm -f err.txt; left
EOF_INNER
unshare -rn bash t_inner.sh
## tcpsvd TERM at the connection limit [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
ulimit -c 0
srv tcpsvd -v -c 1 127.0.0.1 5000 sh -c 'sleep 1; echo done'
(cli 5000 > c1.txt) &
sleep 0.3
(cli 5000 > c2.txt) &
sleep 0.3
kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?
wait %2 %3; cat c1.txt c2.txt; en < err.txt; rm -f err.txt; left
EOF_INNER
unshare -rn bash t_inner.sh
## tcpsvd the end of a child at the limit admits the next [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
srv tcpsvd -v -c 1 127.0.0.1 5000 sh -c 'echo hi'
for i in 1 2 3 4; do cli 5000; done
waitend 4
stop; left
EOF_INNER
unshare -rn bash t_inner.sh
## tcpsvd reaps many short children [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
srv tcpsvd -v 127.0.0.1 5000 true
for i in $(seq 8); do cli 5000; done
waitend 8
ps --ppid $SP -o stat= | grep -c Z
stop; left
EOF_INNER
unshare -rn bash t_inner.sh
## tcpsvd -C: the end of a child frees the host slot [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
srv tcpsvd -v -C 1:Busy 127.0.0.1 5000 sh -c 'echo ok'
for i in 1 2 3; do cli 5000; waitend $i; done
stop; left
EOF_INNER
unshare -rn bash t_inner.sh
## tcpsvd TERM while a child runs and one waits [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
ulimit -c 0
srv tcpsvd -v 127.0.0.1 5000 sh -c 'sleep 0.5'
(cli 5000 >/dev/null) &
sleep 0.2
kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?
wait %2; en < err.txt; rm -f err.txt; left
EOF_INNER
unshare -rn bash t_inner.sh
## tcpsvd INT while a child runs and one waits [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
ulimit -c 0
srv tcpsvd -v 127.0.0.1 5000 sh -c 'sleep 0.5'
(cli 5000 >/dev/null) &
sleep 0.2
kill -INT $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?
wait %2; en < err.txt; rm -f err.txt; left
EOF_INNER
unshare -rn bash t_inner.sh
## tcpsvd HUP while a child runs and one waits [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
ulimit -c 0
srv tcpsvd -v 127.0.0.1 5000 sh -c 'sleep 0.5'
(cli 5000 >/dev/null) &
sleep 0.2
kill -HUP $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?
wait %2; en < err.txt; rm -f err.txt; left
EOF_INNER
unshare -rn bash t_inner.sh
## tcpsvd QUIT while a child runs and one waits [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
ulimit -c 0
srv tcpsvd -v 127.0.0.1 5000 sh -c 'sleep 0.5'
(cli 5000 >/dev/null) &
sleep 0.2
kill -QUIT $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?
wait %2; en < err.txt; rm -f err.txt; left
EOF_INNER
unshare -rn bash t_inner.sh
## tcpsvd USR2 while a child runs and one waits [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
ulimit -c 0
srv tcpsvd -v 127.0.0.1 5000 sh -c 'sleep 0.5'
(cli 5000 >/dev/null) &
sleep 0.2
kill -USR2 $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?
wait %2; en < err.txt; rm -f err.txt; left
EOF_INNER
unshare -rn bash t_inner.sh
## tcpsvd ALRM while a child runs and one waits [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
ulimit -c 0
srv tcpsvd -v 127.0.0.1 5000 sh -c 'sleep 0.5'
(cli 5000 >/dev/null) &
sleep 0.2
kill -ALRM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?
wait %2; en < err.txt; rm -f err.txt; left
EOF_INNER
unshare -rn bash t_inner.sh
## tcpsvd CONT while a child runs and one waits [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
ulimit -c 0
srv tcpsvd -v 127.0.0.1 5000 sh -c 'sleep 0.5'
(cli 5000 >/dev/null) &
sleep 0.2
kill -CONT $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?
wait %2; en < err.txt; rm -f err.txt; left
EOF_INNER
unshare -rn bash t_inner.sh
## tcpsvd the program gets default SIGPIPE [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
srv tcpsvd 127.0.0.1 5000 sh -c "grep -E '^Sig(Ign|Blk)' /proc/\$\$/status"
cli 5000
stop
EOF_INNER
unshare -rn bash t_inner.sh
## udpsvd TERM while idle [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
ulimit -c 0
srv udpsvd -v 127.0.0.1 5000 cat
kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; left
EOF_INNER
unshare -rn bash t_inner.sh
## udpsvd INT while idle [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
ulimit -c 0
srv udpsvd -v 127.0.0.1 5000 cat
kill -INT $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; left
EOF_INNER
unshare -rn bash t_inner.sh
## udpsvd reaps its children [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
en() { sed -E 's/(start|end) [0-9]+/\1 N/; s/:[0-9]{4,5}\b/:PORT/g'; }
srv() { local a="$1"; shift; bb $a "$@" 2>err.txt & SP=$!; if [ "$a" = udpsvd ]; then waitudp 5000; else waitlisten 5000; fi; }
stop() { kill -TERM $SP; { wait $SP; } 2>/dev/null; echo srv-rc=$?; en < err.txt; rm -f err.txt; }
cli() { exec 3<>/dev/tcp/127.0.0.1/${1:-5000}; [ -n "$2" ] && printf "$2" >&3; cat <&3; exec 3<&-; }
waitend() { for i in $(seq 200); do [ "$(grep -c ' end ' err.txt)" -ge "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT end $1"; }
ENVS="env | grep '^TCP\\|^UDP\\|^PROTO' | sort"
left() { sleep 0.3; ps --sid $(ps -o sid= -p $$ | tr -d ' ') -o comm= 2>/dev/null | grep -v -x -e bash -e ps -e grep -e tr -e sleep -e sort -e sed -e cat -e python3 -e head -e tail -e wc | sort | tr '\n' ' '; echo "left:"; }
udp() { python3 - "$@" <<'EOF_P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(3)
s.connect(('127.0.0.1', int(sys.argv[1])))
s.send(sys.argv[2].encode())
try: print(s.recv(100).decode().strip())
except Exception as e: print('no reply')
EOF_P
}
srv udpsvd -v 127.0.0.1 5000 sh -c 'read x; echo got'
for i in 1 2 3; do udp 5000 hi; sleep 0.2; done
ps --ppid $SP -o stat= | grep -c Z
stop; left
EOF_INNER
unshare -rn bash t_inner.sh
