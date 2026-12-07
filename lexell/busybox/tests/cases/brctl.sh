## brctl no args [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
mount -t sysfs sysfs /sys
mk() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
nt() { sed -E 's/ +[0-9]+\.[0-9]{2}/ T/g'; }
bb brctl 2>&1 | head -4; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## brctl unknown command [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
mount -t sysfs sysfs /sys
mk() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
nt() { sed -E 's/ +[0-9]+\.[0-9]{2}/ T/g'; }
bb brctl frob 2>&1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## brctl addbr [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
mount -t sysfs sysfs /sys
mk() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
nt() { sed -E 's/ +[0-9]+\.[0-9]{2}/ T/g'; }
bb brctl addbr br0; echo rc=$?; ls /sys/class/net
EOF_INNER
unshare -rn bash t_inner.sh
## brctl addbr twice [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
mount -t sysfs sysfs /sys
mk() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
nt() { sed -E 's/ +[0-9]+\.[0-9]{2}/ T/g'; }
bb brctl addbr br0; bb brctl addbr br0 2>&1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## brctl addbr trailing args are ignored [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
mount -t sysfs sysfs /sys
mk() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
nt() { sed -E 's/ +[0-9]+\.[0-9]{2}/ T/g'; }
bb brctl addbr br0 extra args; echo rc=$?; ls /sys/class/net
EOF_INNER
unshare -rn bash t_inner.sh
## brctl addbr no name [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
mount -t sysfs sysfs /sys
mk() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
nt() { sed -E 's/ +[0-9]+\.[0-9]{2}/ T/g'; }
bb brctl addbr 2>&1 | head -3; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## brctl addbr long name [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
mount -t sysfs sysfs /sys
mk() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
nt() { sed -E 's/ +[0-9]+\.[0-9]{2}/ T/g'; }
bb brctl addbr abcdefghijklmnopqrstuvwxyz 2>&1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## brctl addbr bad name [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
mount -t sysfs sysfs /sys
mk() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
nt() { sed -E 's/ +[0-9]+\.[0-9]{2}/ T/g'; }
bb brctl addbr 'a/b' 2>&1; echo rc=$?; bb brctl addbr '' 2>&1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## brctl delbr [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
mount -t sysfs sysfs /sys
mk() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
nt() { sed -E 's/ +[0-9]+\.[0-9]{2}/ T/g'; }
bb brctl addbr br0; bb brctl delbr br0; echo rc=$?; ls /sys/class/net
EOF_INNER
unshare -rn bash t_inner.sh
## brctl delbr missing [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
mount -t sysfs sysfs /sys
mk() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
nt() { sed -E 's/ +[0-9]+\.[0-9]{2}/ T/g'; }
bb brctl delbr br0 2>&1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## brctl delbr up bridge [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
mount -t sysfs sysfs /sys
mk() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
nt() { sed -E 's/ +[0-9]+\.[0-9]{2}/ T/g'; }
bb brctl addbr br0; ip link set br0 up; bb brctl delbr br0 2>&1; echo rc=$?; ls /sys/class/net
EOF_INNER
unshare -rn bash t_inner.sh
## brctl delbr not a bridge [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
mount -t sysfs sysfs /sys
mk() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
nt() { sed -E 's/ +[0-9]+\.[0-9]{2}/ T/g'; }
mk 1; bb brctl delbr d1 2>&1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## brctl show empty [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
mount -t sysfs sysfs /sys
mk() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
nt() { sed -E 's/ +[0-9]+\.[0-9]{2}/ T/g'; }
bb brctl show; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## brctl show one bridge [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
mount -t sysfs sysfs /sys
mk() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
nt() { sed -E 's/ +[0-9]+\.[0-9]{2}/ T/g'; }
bb brctl addbr br0; bb brctl show; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## brctl show with ports [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
mount -t sysfs sysfs /sys
mk() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
nt() { sed -E 's/ +[0-9]+\.[0-9]{2}/ T/g'; }
mk 1; mk 2; bb brctl addbr br0; ip link set br0 address 02:aa:00:00:00:01; bb brctl addif br0 d1; bb brctl addif br0 d2; bb brctl show br0; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## brctl show two bridges [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
mount -t sysfs sysfs /sys
mk() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
nt() { sed -E 's/ +[0-9]+\.[0-9]{2}/ T/g'; }
mk 1; bb brctl addbr br0; bb brctl addbr br1; ip link set br0 address 02:aa:00:00:00:01; ip link set br1 address 02:aa:00:00:00:02; bb brctl addif br1 d1; bb brctl show br0 br1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## brctl show without args lists in readdir order [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
mount -t sysfs sysfs /sys
mk() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
nt() { sed -E 's/ +[0-9]+\.[0-9]{2}/ T/g'; }
mk 1; bb brctl addbr br0; ip link set br0 address 02:aa:00:00:00:01; bb brctl show | sort; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## brctl show missing bridge [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
mount -t sysfs sysfs /sys
mk() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
nt() { sed -E 's/ +[0-9]+\.[0-9]{2}/ T/g'; }
bb brctl show nosuch 2>&1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## brctl show not a bridge [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
mount -t sysfs sysfs /sys
mk() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
nt() { sed -E 's/ +[0-9]+\.[0-9]{2}/ T/g'; }
mk 1; bb brctl show d1 2>&1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## brctl show mix [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
mount -t sysfs sysfs /sys
mk() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
nt() { sed -E 's/ +[0-9]+\.[0-9]{2}/ T/g'; }
bb brctl addbr br0; bb brctl show nosuch br0 other 2>&1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## brctl show stp enabled [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
mount -t sysfs sysfs /sys
mk() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
nt() { sed -E 's/ +[0-9]+\.[0-9]{2}/ T/g'; }
bb brctl addbr br0; bb brctl stp br0 on; bb brctl show br0
EOF_INNER
unshare -rn bash t_inner.sh
## brctl addif [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
mount -t sysfs sysfs /sys
mk() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
nt() { sed -E 's/ +[0-9]+\.[0-9]{2}/ T/g'; }
mk 1; bb brctl addbr br0; bb brctl addif br0 d1; echo rc=$?; ls /sys/class/net/br0/brif
EOF_INNER
unshare -rn bash t_inner.sh
## brctl addif twice [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
mount -t sysfs sysfs /sys
mk() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
nt() { sed -E 's/ +[0-9]+\.[0-9]{2}/ T/g'; }
mk 1; bb brctl addbr br0; bb brctl addif br0 d1; bb brctl addif br0 d1 2>&1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## brctl addif missing iface [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
mount -t sysfs sysfs /sys
mk() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
nt() { sed -E 's/ +[0-9]+\.[0-9]{2}/ T/g'; }
bb brctl addbr br0; bb brctl addif br0 nosuch 2>&1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## brctl addif missing bridge [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
mount -t sysfs sysfs /sys
mk() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
nt() { sed -E 's/ +[0-9]+\.[0-9]{2}/ T/g'; }
mk 1; bb brctl addif br9 d1 2>&1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## brctl addif no iface [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
mount -t sysfs sysfs /sys
mk() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
nt() { sed -E 's/ +[0-9]+\.[0-9]{2}/ T/g'; }
bb brctl addbr br0; bb brctl addif br0 2>&1 | head -3; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## brctl addif no args [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
mount -t sysfs sysfs /sys
mk() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
nt() { sed -E 's/ +[0-9]+\.[0-9]{2}/ T/g'; }
bb brctl addif 2>&1 | head -3; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## brctl addif a bridge to itself [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
mount -t sysfs sysfs /sys
mk() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
nt() { sed -E 's/ +[0-9]+\.[0-9]{2}/ T/g'; }
bb brctl addbr br0; bb brctl addif br0 br0 2>&1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## brctl delif [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
mount -t sysfs sysfs /sys
mk() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
nt() { sed -E 's/ +[0-9]+\.[0-9]{2}/ T/g'; }
mk 1; bb brctl addbr br0; bb brctl addif br0 d1; bb brctl delif br0 d1; echo rc=$?; ls /sys/class/net/br0/brif
EOF_INNER
unshare -rn bash t_inner.sh
## brctl delif not a port [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
mount -t sysfs sysfs /sys
mk() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
nt() { sed -E 's/ +[0-9]+\.[0-9]{2}/ T/g'; }
mk 1; bb brctl addbr br0; bb brctl delif br0 d1 2>&1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## brctl delif missing iface [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
mount -t sysfs sysfs /sys
mk() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
nt() { sed -E 's/ +[0-9]+\.[0-9]{2}/ T/g'; }
bb brctl addbr br0; bb brctl delif br0 nosuch 2>&1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## brctl stp values [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
mount -t sysfs sysfs /sys
mk() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
nt() { sed -E 's/ +[0-9]+\.[0-9]{2}/ T/g'; }
bb brctl addbr br0; for v in on off yes no y n 1 0; do bb brctl stp br0 $v; echo $v rc=$? $(cat /sys/class/net/br0/bridge/stp_state); done
EOF_INNER
unshare -rn bash t_inner.sh
## brctl stp bad value [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
mount -t sysfs sysfs /sys
mk() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
nt() { sed -E 's/ +[0-9]+\.[0-9]{2}/ T/g'; }
bb brctl addbr br0; bb brctl stp br0 maybe 2>&1; echo rc=$?; bb brctl stp br0 ON 2>&1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## brctl stp no value [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
mount -t sysfs sysfs /sys
mk() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
nt() { sed -E 's/ +[0-9]+\.[0-9]{2}/ T/g'; }
bb brctl addbr br0; bb brctl stp br0 2>&1 | head -3; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## brctl stp missing bridge [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
mount -t sysfs sysfs /sys
mk() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
nt() { sed -E 's/ +[0-9]+\.[0-9]{2}/ T/g'; }
bb brctl stp nosuch on 2>&1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## brctl stp no args [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
mount -t sysfs sysfs /sys
mk() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
nt() { sed -E 's/ +[0-9]+\.[0-9]{2}/ T/g'; }
bb brctl stp 2>&1 | head -3; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## brctl setageing [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
mount -t sysfs sysfs /sys
mk() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
nt() { sed -E 's/ +[0-9]+\.[0-9]{2}/ T/g'; }
bb brctl addbr br0; bb brctl stp br0 off; for v in 10 2 4 6 8 20 1.5 0.5 2.75; do bb brctl setageing br0 $v 2>&1; echo $v rc=$? $(cat /sys/class/net/br0/bridge/ageing_time); done
EOF_INNER
unshare -rn bash t_inner.sh
## brctl setageing bad values [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
mount -t sysfs sysfs /sys
mk() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
nt() { sed -E 's/ +[0-9]+\.[0-9]{2}/ T/g'; }
bb brctl addbr br0; for v in abc -1 -0.5 '' 1e2 0x10 inf nan 99999999999 3x; do bb brctl setageing br0 "$v" 2>&1; echo "[$v] rc=$? $(cat /sys/class/net/br0/bridge/ageing_time)"; done
EOF_INNER
unshare -rn bash t_inner.sh
## brctl setageing usage [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
mount -t sysfs sysfs /sys
mk() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
nt() { sed -E 's/ +[0-9]+\.[0-9]{2}/ T/g'; }
bb brctl addbr br0; bb brctl setageing br0 2>&1 | head -3; echo rc=${PIPESTATUS[0]}; bb brctl setageing 2>&1 | head -3; echo rc=${PIPESTATUS[0]}; bb brctl setageing nosuch 5 2>&1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## brctl setfd [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
mount -t sysfs sysfs /sys
mk() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
nt() { sed -E 's/ +[0-9]+\.[0-9]{2}/ T/g'; }
bb brctl addbr br0; bb brctl stp br0 off; for v in 10 2 4 6 8 20 1.5 0.5 2.75; do bb brctl setfd br0 $v 2>&1; echo $v rc=$? $(cat /sys/class/net/br0/bridge/forward_delay); done
EOF_INNER
unshare -rn bash t_inner.sh
## brctl setfd bad values [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
mount -t sysfs sysfs /sys
mk() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
nt() { sed -E 's/ +[0-9]+\.[0-9]{2}/ T/g'; }
bb brctl addbr br0; for v in abc -1 -0.5 '' 1e2 0x10 inf nan 99999999999 3x; do bb brctl setfd br0 "$v" 2>&1; echo "[$v] rc=$? $(cat /sys/class/net/br0/bridge/forward_delay)"; done
EOF_INNER
unshare -rn bash t_inner.sh
## brctl setfd usage [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
mount -t sysfs sysfs /sys
mk() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
nt() { sed -E 's/ +[0-9]+\.[0-9]{2}/ T/g'; }
bb brctl addbr br0; bb brctl setfd br0 2>&1 | head -3; echo rc=${PIPESTATUS[0]}; bb brctl setfd 2>&1 | head -3; echo rc=${PIPESTATUS[0]}; bb brctl setfd nosuch 5 2>&1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## brctl sethello [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
mount -t sysfs sysfs /sys
mk() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
nt() { sed -E 's/ +[0-9]+\.[0-9]{2}/ T/g'; }
bb brctl addbr br0; bb brctl stp br0 off; for v in 10 2 4 6 8 20 1.5 0.5 2.75; do bb brctl sethello br0 $v 2>&1; echo $v rc=$? $(cat /sys/class/net/br0/bridge/hello_time); done
EOF_INNER
unshare -rn bash t_inner.sh
## brctl sethello bad values [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
mount -t sysfs sysfs /sys
mk() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
nt() { sed -E 's/ +[0-9]+\.[0-9]{2}/ T/g'; }
bb brctl addbr br0; for v in abc -1 -0.5 '' 1e2 0x10 inf nan 99999999999 3x; do bb brctl sethello br0 "$v" 2>&1; echo "[$v] rc=$? $(cat /sys/class/net/br0/bridge/hello_time)"; done
EOF_INNER
unshare -rn bash t_inner.sh
## brctl sethello usage [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
mount -t sysfs sysfs /sys
mk() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
nt() { sed -E 's/ +[0-9]+\.[0-9]{2}/ T/g'; }
bb brctl addbr br0; bb brctl sethello br0 2>&1 | head -3; echo rc=${PIPESTATUS[0]}; bb brctl sethello 2>&1 | head -3; echo rc=${PIPESTATUS[0]}; bb brctl sethello nosuch 5 2>&1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## brctl setmaxage [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
mount -t sysfs sysfs /sys
mk() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
nt() { sed -E 's/ +[0-9]+\.[0-9]{2}/ T/g'; }
bb brctl addbr br0; bb brctl stp br0 off; for v in 10 2 4 6 8 20 1.5 0.5 2.75; do bb brctl setmaxage br0 $v 2>&1; echo $v rc=$? $(cat /sys/class/net/br0/bridge/max_age); done
EOF_INNER
unshare -rn bash t_inner.sh
## brctl setmaxage bad values [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
mount -t sysfs sysfs /sys
mk() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
nt() { sed -E 's/ +[0-9]+\.[0-9]{2}/ T/g'; }
bb brctl addbr br0; for v in abc -1 -0.5 '' 1e2 0x10 inf nan 99999999999 3x; do bb brctl setmaxage br0 "$v" 2>&1; echo "[$v] rc=$? $(cat /sys/class/net/br0/bridge/max_age)"; done
EOF_INNER
unshare -rn bash t_inner.sh
## brctl setmaxage usage [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
mount -t sysfs sysfs /sys
mk() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
nt() { sed -E 's/ +[0-9]+\.[0-9]{2}/ T/g'; }
bb brctl addbr br0; bb brctl setmaxage br0 2>&1 | head -3; echo rc=${PIPESTATUS[0]}; bb brctl setmaxage 2>&1 | head -3; echo rc=${PIPESTATUS[0]}; bb brctl setmaxage nosuch 5 2>&1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## brctl setbridgeprio [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
mount -t sysfs sysfs /sys
mk() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
nt() { sed -E 's/ +[0-9]+\.[0-9]{2}/ T/g'; }
bb brctl addbr br0; ip link set br0 address 02:aa:00:00:00:01; for v in 0 1 100 32768 65535 65536 -1 abc; do bb brctl setbridgeprio br0 $v 2>&1; echo $v rc=$? $(cat /sys/class/net/br0/bridge/priority) $(cat /sys/class/net/br0/bridge/bridge_id); done
EOF_INNER
unshare -rn bash t_inner.sh
## brctl setbridgeprio usage [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
mount -t sysfs sysfs /sys
mk() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
nt() { sed -E 's/ +[0-9]+\.[0-9]{2}/ T/g'; }
bb brctl addbr br0; bb brctl setbridgeprio br0 2>&1 | head -3; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## brctl setportprio [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
mount -t sysfs sysfs /sys
mk() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
nt() { sed -E 's/ +[0-9]+\.[0-9]{2}/ T/g'; }
mk 1; bb brctl addbr br0; bb brctl addif br0 d1; for v in 0 16 32 63 64 -1 x; do bb brctl setportprio br0 d1 $v 2>&1; echo $v rc=$? $(cat /sys/class/net/d1/brport/priority); done
EOF_INNER
unshare -rn bash t_inner.sh
## brctl setportprio ignores the bridge [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
mount -t sysfs sysfs /sys
mk() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
nt() { sed -E 's/ +[0-9]+\.[0-9]{2}/ T/g'; }
mk 1; bb brctl addbr br0; bb brctl addif br0 d1; bb brctl setportprio nosuch d1 5; echo rc=$?; cat /sys/class/net/d1/brport/priority
EOF_INNER
unshare -rn bash t_inner.sh
## brctl setportprio usage [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
mount -t sysfs sysfs /sys
mk() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
nt() { sed -E 's/ +[0-9]+\.[0-9]{2}/ T/g'; }
mk 1; bb brctl addbr br0; bb brctl setportprio br0 d1 2>&1 | head -3; echo rc=${PIPESTATUS[0]}; bb brctl setportprio br0 2>&1 | head -3; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## brctl setportprio not a port [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
mount -t sysfs sysfs /sys
mk() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
nt() { sed -E 's/ +[0-9]+\.[0-9]{2}/ T/g'; }
mk 1; bb brctl addbr br0; bb brctl setportprio br0 d1 5 2>&1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## brctl setpathcost [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
mount -t sysfs sysfs /sys
mk() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
nt() { sed -E 's/ +[0-9]+\.[0-9]{2}/ T/g'; }
mk 1; bb brctl addbr br0; bb brctl addif br0 d1; for v in 1 100 19 65535 4294967295 4294967296 0 -5; do bb brctl setpathcost br0 d1 $v 2>&1; echo $v rc=$? $(cat /sys/class/net/d1/brport/path_cost); done
EOF_INNER
unshare -rn bash t_inner.sh
## brctl setpathcost usage [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
mount -t sysfs sysfs /sys
mk() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
nt() { sed -E 's/ +[0-9]+\.[0-9]{2}/ T/g'; }
mk 1; bb brctl addbr br0; bb brctl setpathcost br0 d1 2>&1 | head -3; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## brctl showmacs empty [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
mount -t sysfs sysfs /sys
mk() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
nt() { sed -E 's/ +[0-9]+\.[0-9]{2}/ T/g'; }
bb brctl addbr br0; bb brctl showmacs br0; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## brctl showmacs local entries [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
mount -t sysfs sysfs /sys
mk() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
nt() { sed -E 's/ +[0-9]+\.[0-9]{2}/ T/g'; }
mk 1; mk 2; bb brctl addbr br0; ip link set br0 address 02:aa:00:00:00:01; bb brctl addif br0 d2; bb brctl addif br0 d1; ip link set d1 up; ip link set d2 up; ip link set br0 up; bb brctl showmacs br0 | nt; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## brctl showmacs missing bridge [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
mount -t sysfs sysfs /sys
mk() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
nt() { sed -E 's/ +[0-9]+\.[0-9]{2}/ T/g'; }
bb brctl showmacs nosuch 2>&1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## brctl showmacs not a bridge [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
mount -t sysfs sysfs /sys
mk() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
nt() { sed -E 's/ +[0-9]+\.[0-9]{2}/ T/g'; }
mk 1; bb brctl showmacs d1 2>&1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## brctl showmacs no args [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
mount -t sysfs sysfs /sys
mk() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
nt() { sed -E 's/ +[0-9]+\.[0-9]{2}/ T/g'; }
bb brctl showmacs 2>&1 | head -3; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## brctl showmacs static entry [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
mount -t sysfs sysfs /sys
mk() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
nt() { sed -E 's/ +[0-9]+\.[0-9]{2}/ T/g'; }
mk 1; bb brctl addbr br0; ip link set br0 address 02:aa:00:00:00:01; bb brctl addif br0 d1; ip link set d1 up; ip link set br0 up; bridge fdb add 02:ee:00:00:00:09 dev d1 master static 2>/dev/null; bridge fdb add 02:ee:00:00:00:03 dev d1 master static 2>/dev/null; bb brctl showmacs br0 | nt
EOF_INNER
unshare -rn bash t_inner.sh
## brctl showstp empty bridge [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
mount -t sysfs sysfs /sys
mk() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
nt() { sed -E 's/ +[0-9]+\.[0-9]{2}/ T/g'; }
bb brctl addbr br0; ip link set br0 address 02:aa:00:00:00:01; bb brctl showstp br0; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## brctl showstp with ports [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
mount -t sysfs sysfs /sys
mk() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
nt() { sed -E 's/ +[0-9]+\.[0-9]{2}/ T/g'; }
mk 1; mk 2; bb brctl addbr br0; ip link set br0 address 02:aa:00:00:00:01; bb brctl addif br0 d1; bb brctl addif br0 d2; bb brctl showstp br0; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## brctl showstp ports up [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
mount -t sysfs sysfs /sys
mk() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
nt() { sed -E 's/ +[0-9]+\.[0-9]{2}/ T/g'; }
mk 1; mk 2; bb brctl addbr br0; ip link set br0 address 02:aa:00:00:00:01; bb brctl addif br0 d1; bb brctl addif br0 d2; ip link set d1 up; ip link set d2 up; ip link set br0 up; bb brctl showstp br0 | sed -E 's/[0-9]+\.[0-9]{2}/T/g'; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## brctl showstp stp on [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
mount -t sysfs sysfs /sys
mk() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
nt() { sed -E 's/ +[0-9]+\.[0-9]{2}/ T/g'; }
mk 1; bb brctl addbr br0; ip link set br0 address 02:aa:00:00:00:01; bb brctl addif br0 d1; bb brctl stp br0 on; ip link set d1 up; ip link set br0 up; sleep 0.3; bb brctl showstp br0 | sed -E 's/[0-9]+\.[0-9]{2}/T/g'; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## brctl showstp changed timers [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
mount -t sysfs sysfs /sys
mk() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
nt() { sed -E 's/ +[0-9]+\.[0-9]{2}/ T/g'; }
bb brctl addbr br0; ip link set br0 address 02:aa:00:00:00:01; bb brctl setageing br0 100; bb brctl setfd br0 10; bb brctl sethello br0 3; bb brctl setmaxage br0 12; bb brctl showstp br0
EOF_INNER
unshare -rn bash t_inner.sh
## brctl showstp missing bridge [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
mount -t sysfs sysfs /sys
mk() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
nt() { sed -E 's/ +[0-9]+\.[0-9]{2}/ T/g'; }
bb brctl showstp nosuch 2>&1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## brctl showstp not a bridge [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
mount -t sysfs sysfs /sys
mk() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
nt() { sed -E 's/ +[0-9]+\.[0-9]{2}/ T/g'; }
mk 1; bb brctl showstp d1 2>&1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## brctl showstp no args [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
mount -t sysfs sysfs /sys
mk() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
nt() { sed -E 's/ +[0-9]+\.[0-9]{2}/ T/g'; }
bb brctl showstp 2>&1 | head -3; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## brctl showstp hairpin [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
mount -t sysfs sysfs /sys
mk() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
nt() { sed -E 's/ +[0-9]+\.[0-9]{2}/ T/g'; }
mk 1; bb brctl addbr br0; ip link set br0 address 02:aa:00:00:00:01; bb brctl addif br0 d1; echo 1 > /sys/class/net/d1/brport/hairpin_mode; bb brctl showstp br0
EOF_INNER
unshare -rn bash t_inner.sh
## brctl keyword is exact [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
mount -t sysfs sysfs /sys
mk() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
nt() { sed -E 's/ +[0-9]+\.[0-9]{2}/ T/g'; }
bb brctl SHOW 2>&1; echo rc=$?; bb brctl shows 2>&1; echo rc=$?; bb brctl '' 2>&1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## brctl without sysfs [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
mount -t sysfs sysfs /sys
mk() { ip link add d$1 address 02:00:00:00:00:0$1 type dummy; }
nt() { sed -E 's/ +[0-9]+\.[0-9]{2}/ T/g'; }
umount /sys 2>/dev/null; mount -t tmpfs tmpfs /sys; bb brctl show 2>&1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
