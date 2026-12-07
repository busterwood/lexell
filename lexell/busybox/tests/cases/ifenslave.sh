## ifenslave one slave [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
mkd() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
mkb() { ip link add $1 address 02:bb:00:00:00:0${1: -1} type bond ${2:+mode $2}; ip link set $1 up; }
lk() { ip -o link show | sed -E 's/^[0-9]+: //; s/ qlen [0-9]+//; s/ master / master /' | cut -d' ' -f1-3,5-8,13- ; }
mac() { cat /sys/class/net/$1/address; }
mkd 1; mkb bond0; bb ifenslave bond0 d1; echo rc=$?; mac bond0; mac d1; cat /sys/class/net/bond0/bonding/slaves
EOF_INNER
unshare -rn bash t_inner.sh
## ifenslave two slaves [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
mkd() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
mkb() { ip link add $1 address 02:bb:00:00:00:0${1: -1} type bond ${2:+mode $2}; ip link set $1 up; }
lk() { ip -o link show | sed -E 's/^[0-9]+: //; s/ qlen [0-9]+//; s/ master / master /' | cut -d' ' -f1-3,5-8,13- ; }
mac() { cat /sys/class/net/$1/address; }
mkd 1; mkd 2; mkb bond0; bb ifenslave bond0 d1 d2; echo rc=$?; mac bond0; mac d1; mac d2; cat /sys/class/net/bond0/bonding/slaves
EOF_INNER
unshare -rn bash t_inner.sh
## ifenslave slave becomes up with the bond [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
mkd() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
mkb() { ip link add $1 address 02:bb:00:00:00:0${1: -1} type bond ${2:+mode $2}; ip link set $1 up; }
lk() { ip -o link show | sed -E 's/^[0-9]+: //; s/ qlen [0-9]+//; s/ master / master /' | cut -d' ' -f1-3,5-8,13- ; }
mac() { cat /sys/class/net/$1/address; }
mkd 1; mkb bond0; ip link set d1 up; bb ifenslave bond0 d1; echo rc=$?; ip -o link show d1 | grep -c 'UP'
EOF_INNER
unshare -rn bash t_inner.sh
## ifenslave already a slave [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
mkd() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
mkb() { ip link add $1 address 02:bb:00:00:00:0${1: -1} type bond ${2:+mode $2}; ip link set $1 up; }
lk() { ip -o link show | sed -E 's/^[0-9]+: //; s/ qlen [0-9]+//; s/ master / master /' | cut -d' ' -f1-3,5-8,13- ; }
mac() { cat /sys/class/net/$1/address; }
mkd 1; mkb bond0; bb ifenslave bond0 d1; bb ifenslave bond0 d1 2>&1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ifenslave slave of another bond [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
mkd() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
mkb() { ip link add $1 address 02:bb:00:00:00:0${1: -1} type bond ${2:+mode $2}; ip link set $1 up; }
lk() { ip -o link show | sed -E 's/^[0-9]+: //; s/ qlen [0-9]+//; s/ master / master /' | cut -d' ' -f1-3,5-8,13- ; }
mac() { cat /sys/class/net/$1/address; }
mkd 1; mkb bond0; mkb bond1; bb ifenslave bond0 d1; bb ifenslave bond1 d1 2>&1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ifenslave not a master [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
mkd() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
mkb() { ip link add $1 address 02:bb:00:00:00:0${1: -1} type bond ${2:+mode $2}; ip link set $1 up; }
lk() { ip -o link show | sed -E 's/^[0-9]+: //; s/ qlen [0-9]+//; s/ master / master /' | cut -d' ' -f1-3,5-8,13- ; }
mac() { cat /sys/class/net/$1/address; }
mkd 1; mkd 2; ip link set d1 up; bb ifenslave d1 d2 2>&1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ifenslave bond not up [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
mkd() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
mkb() { ip link add $1 address 02:bb:00:00:00:0${1: -1} type bond ${2:+mode $2}; ip link set $1 up; }
lk() { ip -o link show | sed -E 's/^[0-9]+: //; s/ qlen [0-9]+//; s/ master / master /' | cut -d' ' -f1-3,5-8,13- ; }
mac() { cat /sys/class/net/$1/address; }
mkd 1; ip link add bond0 type bond; bb ifenslave bond0 d1 2>&1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ifenslave missing master [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
mkd() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
mkb() { ip link add $1 address 02:bb:00:00:00:0${1: -1} type bond ${2:+mode $2}; ip link set $1 up; }
lk() { ip -o link show | sed -E 's/^[0-9]+: //; s/ qlen [0-9]+//; s/ master / master /' | cut -d' ' -f1-3,5-8,13- ; }
mac() { cat /sys/class/net/$1/address; }
mkd 1; bb ifenslave nosuch d1 2>&1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ifenslave missing slave [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
mkd() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
mkb() { ip link add $1 address 02:bb:00:00:00:0${1: -1} type bond ${2:+mode $2}; ip link set $1 up; }
lk() { ip -o link show | sed -E 's/^[0-9]+: //; s/ qlen [0-9]+//; s/ master / master /' | cut -d' ' -f1-3,5-8,13- ; }
mac() { cat /sys/class/net/$1/address; }
mkb bond0; bb ifenslave bond0 nosuch 2>&1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ifenslave good and missing slave [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
mkd() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
mkb() { ip link add $1 address 02:bb:00:00:00:0${1: -1} type bond ${2:+mode $2}; ip link set $1 up; }
lk() { ip -o link show | sed -E 's/^[0-9]+: //; s/ qlen [0-9]+//; s/ master / master /' | cut -d' ' -f1-3,5-8,13- ; }
mac() { cat /sys/class/net/$1/address; }
mkd 1; mkb bond0; bb ifenslave bond0 nosuch d1 2>&1; echo rc=$?; cat /sys/class/net/bond0/bonding/slaves
EOF_INNER
unshare -rn bash t_inner.sh
## ifenslave missing then good keeps going [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
mkd() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
mkb() { ip link add $1 address 02:bb:00:00:00:0${1: -1} type bond ${2:+mode $2}; ip link set $1 up; }
lk() { ip -o link show | sed -E 's/^[0-9]+: //; s/ qlen [0-9]+//; s/ master / master /' | cut -d' ' -f1-3,5-8,13- ; }
mac() { cat /sys/class/net/$1/address; }
mkd 1; mkd 2; mkb bond0; bb ifenslave bond0 d1 nosuch d2 2>&1; echo rc=$?; cat /sys/class/net/bond0/bonding/slaves
EOF_INNER
unshare -rn bash t_inner.sh
## ifenslave enslave bond to itself [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
mkd() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
mkb() { ip link add $1 address 02:bb:00:00:00:0${1: -1} type bond ${2:+mode $2}; ip link set $1 up; }
lk() { ip -o link show | sed -E 's/^[0-9]+: //; s/ qlen [0-9]+//; s/ master / master /' | cut -d' ' -f1-3,5-8,13- ; }
mac() { cat /sys/class/net/$1/address; }
mkb bond0; bb ifenslave bond0 bond0 2>&1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ifenslave mtu follows the master [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
mkd() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
mkb() { ip link add $1 address 02:bb:00:00:00:0${1: -1} type bond ${2:+mode $2}; ip link set $1 up; }
lk() { ip -o link show | sed -E 's/^[0-9]+: //; s/ qlen [0-9]+//; s/ master / master /' | cut -d' ' -f1-3,5-8,13- ; }
mac() { cat /sys/class/net/$1/address; }
mkd 1; mkb bond0; ip link set d1 mtu 1400; ip link set bond0 mtu 1450; bb ifenslave bond0 d1; echo rc=$?; cat /sys/class/net/d1/mtu /sys/class/net/bond0/mtu
EOF_INNER
unshare -rn bash t_inner.sh
## ifenslave addresses of the slave are cleared [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
mkd() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
mkb() { ip link add $1 address 02:bb:00:00:00:0${1: -1} type bond ${2:+mode $2}; ip link set $1 up; }
lk() { ip -o link show | sed -E 's/^[0-9]+: //; s/ qlen [0-9]+//; s/ master / master /' | cut -d' ' -f1-3,5-8,13- ; }
mac() { cat /sys/class/net/$1/address; }
mkd 1; mkb bond0; ip addr add 10.1.1.1/24 dev d1; bb ifenslave bond0 d1; echo rc=$?; ip -4 -o addr show dev d1 | wc -l
EOF_INNER
unshare -rn bash t_inner.sh
## ifenslave -d [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
mkd() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
mkb() { ip link add $1 address 02:bb:00:00:00:0${1: -1} type bond ${2:+mode $2}; ip link set $1 up; }
lk() { ip -o link show | sed -E 's/^[0-9]+: //; s/ qlen [0-9]+//; s/ master / master /' | cut -d' ' -f1-3,5-8,13- ; }
mac() { cat /sys/class/net/$1/address; }
mkd 1; mkd 2; mkb bond0; bb ifenslave bond0 d1 d2; bb ifenslave -d bond0 d1; echo rc=$?; cat /sys/class/net/bond0/bonding/slaves; cat /sys/class/net/d1/mtu
EOF_INNER
unshare -rn bash t_inner.sh
## ifenslave -d two [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
mkd() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
mkb() { ip link add $1 address 02:bb:00:00:00:0${1: -1} type bond ${2:+mode $2}; ip link set $1 up; }
lk() { ip -o link show | sed -E 's/^[0-9]+: //; s/ qlen [0-9]+//; s/ master / master /' | cut -d' ' -f1-3,5-8,13- ; }
mac() { cat /sys/class/net/$1/address; }
mkd 1; mkd 2; mkb bond0; bb ifenslave bond0 d1 d2; bb ifenslave -d bond0 d1 d2; echo rc=$?; cat /sys/class/net/bond0/bonding/slaves
EOF_INNER
unshare -rn bash t_inner.sh
## ifenslave --detach [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
mkd() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
mkb() { ip link add $1 address 02:bb:00:00:00:0${1: -1} type bond ${2:+mode $2}; ip link set $1 up; }
lk() { ip -o link show | sed -E 's/^[0-9]+: //; s/ qlen [0-9]+//; s/ master / master /' | cut -d' ' -f1-3,5-8,13- ; }
mac() { cat /sys/class/net/$1/address; }
mkd 1; mkb bond0; bb ifenslave bond0 d1; bb ifenslave --detach bond0 d1; echo rc=$?; cat /sys/class/net/bond0/bonding/slaves
EOF_INNER
unshare -rn bash t_inner.sh
## ifenslave -d not a slave [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
mkd() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
mkb() { ip link add $1 address 02:bb:00:00:00:0${1: -1} type bond ${2:+mode $2}; ip link set $1 up; }
lk() { ip -o link show | sed -E 's/^[0-9]+: //; s/ qlen [0-9]+//; s/ master / master /' | cut -d' ' -f1-3,5-8,13- ; }
mac() { cat /sys/class/net/$1/address; }
mkd 1; mkb bond0; bb ifenslave -d bond0 d1 2>&1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ifenslave -d missing slave [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
mkd() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
mkb() { ip link add $1 address 02:bb:00:00:00:0${1: -1} type bond ${2:+mode $2}; ip link set $1 up; }
lk() { ip -o link show | sed -E 's/^[0-9]+: //; s/ qlen [0-9]+//; s/ master / master /' | cut -d' ' -f1-3,5-8,13- ; }
mac() { cat /sys/class/net/$1/address; }
mkb bond0; bb ifenslave -d bond0 nosuch 2>&1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ifenslave -d slave of another [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
mkd() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
mkb() { ip link add $1 address 02:bb:00:00:00:0${1: -1} type bond ${2:+mode $2}; ip link set $1 up; }
lk() { ip -o link show | sed -E 's/^[0-9]+: //; s/ qlen [0-9]+//; s/ master / master /' | cut -d' ' -f1-3,5-8,13- ; }
mac() { cat /sys/class/net/$1/address; }
mkd 1; mkb bond0; mkb bond1; bb ifenslave bond0 d1; bb ifenslave -d bond1 d1 2>&1; echo rc=$?; cat /sys/class/net/bond0/bonding/slaves
EOF_INNER
unshare -rn bash t_inner.sh
## ifenslave -d no slaves lists [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
mkd() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
mkb() { ip link add $1 address 02:bb:00:00:00:0${1: -1} type bond ${2:+mode $2}; ip link set $1 up; }
lk() { ip -o link show | sed -E 's/^[0-9]+: //; s/ qlen [0-9]+//; s/ master / master /' | cut -d' ' -f1-3,5-8,13- ; }
mac() { cat /sys/class/net/$1/address; }
mkb bond0; bb ifenslave -d bond0 2>&1 | head -20; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## ifenslave -c [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
mkd() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
mkb() { ip link add $1 address 02:bb:00:00:00:0${1: -1} type bond ${2:+mode $2}; ip link set $1 up; }
lk() { ip -o link show | sed -E 's/^[0-9]+: //; s/ qlen [0-9]+//; s/ master / master /' | cut -d' ' -f1-3,5-8,13- ; }
mac() { cat /sys/class/net/$1/address; }
mkd 1; mkd 2; mkb bond0 active-backup; bb ifenslave bond0 d1 d2; ip link set d1 up; ip link set d2 up; bb ifenslave -c bond0 d2; echo rc=$?; cat /sys/class/net/bond0/bonding/active_slave
EOF_INNER
unshare -rn bash t_inner.sh
## ifenslave --change-active [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
mkd() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
mkb() { ip link add $1 address 02:bb:00:00:00:0${1: -1} type bond ${2:+mode $2}; ip link set $1 up; }
lk() { ip -o link show | sed -E 's/^[0-9]+: //; s/ qlen [0-9]+//; s/ master / master /' | cut -d' ' -f1-3,5-8,13- ; }
mac() { cat /sys/class/net/$1/address; }
mkd 1; mkd 2; mkb bond0 active-backup; bb ifenslave bond0 d1 d2; ip link set d1 up; ip link set d2 up; bb ifenslave --change-active bond0 d2; echo rc=$?; cat /sys/class/net/bond0/bonding/active_slave
EOF_INNER
unshare -rn bash t_inner.sh
## ifenslave -c not a slave [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
mkd() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
mkb() { ip link add $1 address 02:bb:00:00:00:0${1: -1} type bond ${2:+mode $2}; ip link set $1 up; }
lk() { ip -o link show | sed -E 's/^[0-9]+: //; s/ qlen [0-9]+//; s/ master / master /' | cut -d' ' -f1-3,5-8,13- ; }
mac() { cat /sys/class/net/$1/address; }
mkd 1; mkb bond0 active-backup; bb ifenslave -c bond0 d1 2>&1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ifenslave -c wrong mode [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
mkd() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
mkb() { ip link add $1 address 02:bb:00:00:00:0${1: -1} type bond ${2:+mode $2}; ip link set $1 up; }
lk() { ip -o link show | sed -E 's/^[0-9]+: //; s/ qlen [0-9]+//; s/ master / master /' | cut -d' ' -f1-3,5-8,13- ; }
mac() { cat /sys/class/net/$1/address; }
mkd 1; mkd 2; mkb bond0; bb ifenslave bond0 d1 d2; bb ifenslave -c bond0 d2 2>&1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ifenslave -c missing [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
mkd() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
mkb() { ip link add $1 address 02:bb:00:00:00:0${1: -1} type bond ${2:+mode $2}; ip link set $1 up; }
lk() { ip -o link show | sed -E 's/^[0-9]+: //; s/ qlen [0-9]+//; s/ master / master /' | cut -d' ' -f1-3,5-8,13- ; }
mac() { cat /sys/class/net/$1/address; }
mkb bond0 active-backup; bb ifenslave -c bond0 nosuch 2>&1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ifenslave -c no slave lists [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
mkd() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
mkb() { ip link add $1 address 02:bb:00:00:00:0${1: -1} type bond ${2:+mode $2}; ip link set $1 up; }
lk() { ip -o link show | sed -E 's/^[0-9]+: //; s/ qlen [0-9]+//; s/ master / master /' | cut -d' ' -f1-3,5-8,13- ; }
mac() { cat /sys/class/net/$1/address; }
mkb bond0; bb ifenslave -c bond0 2>&1 | head -20; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## ifenslave -f [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
mkd() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
mkb() { ip link add $1 address 02:bb:00:00:00:0${1: -1} type bond ${2:+mode $2}; ip link set $1 up; }
lk() { ip -o link show | sed -E 's/^[0-9]+: //; s/ qlen [0-9]+//; s/ master / master /' | cut -d' ' -f1-3,5-8,13- ; }
mac() { cat /sys/class/net/$1/address; }
mkd 1; mkb bond0; bb ifenslave -f bond0 d1; echo rc=$?; cat /sys/class/net/bond0/bonding/slaves
EOF_INNER
unshare -rn bash t_inner.sh
## ifenslave two options [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
mkd() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
mkb() { ip link add $1 address 02:bb:00:00:00:0${1: -1} type bond ${2:+mode $2}; ip link set $1 up; }
lk() { ip -o link show | sed -E 's/^[0-9]+: //; s/ qlen [0-9]+//; s/ master / master /' | cut -d' ' -f1-3,5-8,13- ; }
mac() { cat /sys/class/net/$1/address; }
mkd 1; mkb bond0; bb ifenslave -c -d bond0 d1 2>&1 | head -3; echo rc=${PIPESTATUS[0]}; bb ifenslave -fd bond0 d1 2>&1 | head -3; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## ifenslave -a alone [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
mkd() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
mkb() { ip link add $1 address 02:bb:00:00:00:0${1: -1} type bond ${2:+mode $2}; ip link set $1 up; }
lk() { ip -o link show | sed -E 's/^[0-9]+: //; s/ qlen [0-9]+//; s/ master / master /' | cut -d' ' -f1-3,5-8,13- ; }
mac() { cat /sys/class/net/$1/address; }
mkb bond0; bb ifenslave -a bond0 2>&1 | head -20; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## ifenslave show all [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
mkd() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
mkb() { ip link add $1 address 02:bb:00:00:00:0${1: -1} type bond ${2:+mode $2}; ip link set $1 up; }
lk() { ip -o link show | sed -E 's/^[0-9]+: //; s/ qlen [0-9]+//; s/ master / master /' | cut -d' ' -f1-3,5-8,13- ; }
mac() { cat /sys/class/net/$1/address; }
mkd 1; mkb bond0; ip addr add 10.9.0.1/24 dev d1; bb ifenslave; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ifenslave show one [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
mkd() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
mkb() { ip link add $1 address 02:bb:00:00:00:0${1: -1} type bond ${2:+mode $2}; ip link set $1 up; }
lk() { ip -o link show | sed -E 's/^[0-9]+: //; s/ qlen [0-9]+//; s/ master / master /' | cut -d' ' -f1-3,5-8,13- ; }
mac() { cat /sys/class/net/$1/address; }
mkd 1; mkb bond0; bb ifenslave bond0; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ifenslave show one with a slave [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
mkd() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
mkb() { ip link add $1 address 02:bb:00:00:00:0${1: -1} type bond ${2:+mode $2}; ip link set $1 up; }
lk() { ip -o link show | sed -E 's/^[0-9]+: //; s/ qlen [0-9]+//; s/ master / master /' | cut -d' ' -f1-3,5-8,13- ; }
mac() { cat /sys/class/net/$1/address; }
mkd 1; mkb bond0; bb ifenslave bond0 d1; bb ifenslave bond0; bb ifenslave d1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ifenslave show missing [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
mkd() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
mkb() { ip link add $1 address 02:bb:00:00:00:0${1: -1} type bond ${2:+mode $2}; ip link set $1 up; }
lk() { ip -o link show | sed -E 's/^[0-9]+: //; s/ qlen [0-9]+//; s/ master / master /' | cut -d' ' -f1-3,5-8,13- ; }
mac() { cat /sys/class/net/$1/address; }
bb ifenslave nosuch 2>&1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ifenslave show non-bond [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
mkd() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
mkb() { ip link add $1 address 02:bb:00:00:00:0${1: -1} type bond ${2:+mode $2}; ip link set $1 up; }
lk() { ip -o link show | sed -E 's/^[0-9]+: //; s/ qlen [0-9]+//; s/ master / master /' | cut -d' ' -f1-3,5-8,13- ; }
mac() { cat /sys/class/net/$1/address; }
mkd 1; bb ifenslave d1 2>&1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ifenslave show lo [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
mkd() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
mkb() { ip link add $1 address 02:bb:00:00:00:0${1: -1} type bond ${2:+mode $2}; ip link set $1 up; }
lk() { ip -o link show | sed -E 's/^[0-9]+: //; s/ qlen [0-9]+//; s/ master / master /' | cut -d' ' -f1-3,5-8,13- ; }
mac() { cat /sys/class/net/$1/address; }
bb ifenslave lo 2>&1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ifenslave unknown option [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
mkd() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
mkb() { ip link add $1 address 02:bb:00:00:00:0${1: -1} type bond ${2:+mode $2}; ip link set $1 up; }
lk() { ip -o link show | sed -E 's/^[0-9]+: //; s/ qlen [0-9]+//; s/ master / master /' | cut -d' ' -f1-3,5-8,13- ; }
mac() { cat /sys/class/net/$1/address; }
bb ifenslave -z bond0 2>&1 | head -3; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## ifenslave long iface name [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
mkd() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
mkb() { ip link add $1 address 02:bb:00:00:00:0${1: -1} type bond ${2:+mode $2}; ip link set $1 up; }
lk() { ip -o link show | sed -E 's/^[0-9]+: //; s/ qlen [0-9]+//; s/ master / master /' | cut -d' ' -f1-3,5-8,13- ; }
mac() { cat /sys/class/net/$1/address; }
mkd 1; mkb bond0; bb ifenslave bond0 abcdefghijklmnopqrstuvwxyz 2>&1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ifenslave mac of the second slave follows the master [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
mkd() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
mkb() { ip link add $1 address 02:bb:00:00:00:0${1: -1} type bond ${2:+mode $2}; ip link set $1 up; }
lk() { ip -o link show | sed -E 's/^[0-9]+: //; s/ qlen [0-9]+//; s/ master / master /' | cut -d' ' -f1-3,5-8,13- ; }
mac() { cat /sys/class/net/$1/address; }
mkd 1; mkd 2; mkb bond0; bb ifenslave bond0 d1; bb ifenslave bond0 d2; mac bond0; mac d1; mac d2
EOF_INNER
unshare -rn bash t_inner.sh
## ifenslave slave in a different mode [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
mkd() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
mkb() { ip link add $1 address 02:bb:00:00:00:0${1: -1} type bond ${2:+mode $2}; ip link set $1 up; }
lk() { ip -o link show | sed -E 's/^[0-9]+: //; s/ qlen [0-9]+//; s/ master / master /' | cut -d' ' -f1-3,5-8,13- ; }
mac() { cat /sys/class/net/$1/address; }
mkd 1; mkd 2; mkb bond0 active-backup; bb ifenslave bond0 d1 d2; cat /sys/class/net/bond0/bonding/mode; cat /sys/class/net/bond0/bonding/slaves
EOF_INNER
unshare -rn bash t_inner.sh
