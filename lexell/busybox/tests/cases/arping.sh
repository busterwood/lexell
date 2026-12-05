## arping reply [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
unshare -n sleep 100 & PEER=$!
for i in $(seq 100); do [ "$(readlink /proc/$PEER/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v1 netns $PEER
ip link set v0 up; ip addr add 10.1.0.1/24 dev v0
pe() { nsenter -t $PEER -n "$@"; }
pe ip link set lo up; pe ip link set v1 up; pe ip addr add 10.1.0.2/24 dev v1
nrm() { sed -E 's/[0-9]+\.[0-9]{3}ms/Nms/'; }
bb arping -c 1 -I v0 10.1.0.2 2>&1 | nrm; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## arping reply 3 [timeout=30]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
unshare -n sleep 100 & PEER=$!
for i in $(seq 100); do [ "$(readlink /proc/$PEER/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v1 netns $PEER
ip link set v0 up; ip addr add 10.1.0.1/24 dev v0
pe() { nsenter -t $PEER -n "$@"; }
pe ip link set lo up; pe ip link set v1 up; pe ip addr add 10.1.0.2/24 dev v1
nrm() { sed -E 's/[0-9]+\.[0-9]{3}ms/Nms/'; }
bb arping -c 3 -I v0 10.1.0.2 2>&1 | nrm; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## arping -q [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
unshare -n sleep 100 & PEER=$!
for i in $(seq 100); do [ "$(readlink /proc/$PEER/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v1 netns $PEER
ip link set v0 up; ip addr add 10.1.0.1/24 dev v0
pe() { nsenter -t $PEER -n "$@"; }
pe ip link set lo up; pe ip link set v1 up; pe ip addr add 10.1.0.2/24 dev v1
nrm() { sed -E 's/[0-9]+\.[0-9]{3}ms/Nms/'; }
bb arping -q -c 1 -I v0 10.1.0.2; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## arping -q no reply [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
unshare -n sleep 100 & PEER=$!
for i in $(seq 100); do [ "$(readlink /proc/$PEER/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v1 netns $PEER
ip link set v0 up; ip addr add 10.1.0.1/24 dev v0
pe() { nsenter -t $PEER -n "$@"; }
pe ip link set lo up; pe ip link set v1 up; pe ip addr add 10.1.0.2/24 dev v1
nrm() { sed -E 's/[0-9]+\.[0-9]{3}ms/Nms/'; }
bb arping -q -c 1 -w 1 -I v0 10.1.0.99; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## arping no reply [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
unshare -n sleep 100 & PEER=$!
for i in $(seq 100); do [ "$(readlink /proc/$PEER/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v1 netns $PEER
ip link set v0 up; ip addr add 10.1.0.1/24 dev v0
pe() { nsenter -t $PEER -n "$@"; }
pe ip link set lo up; pe ip link set v1 up; pe ip addr add 10.1.0.2/24 dev v1
nrm() { sed -E 's/[0-9]+\.[0-9]{3}ms/Nms/'; }
bb arping -c 1 -w 1 -I v0 10.1.0.99 2>&1 | nrm; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## arping no reply 2 probes [timeout=30]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
unshare -n sleep 100 & PEER=$!
for i in $(seq 100); do [ "$(readlink /proc/$PEER/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v1 netns $PEER
ip link set v0 up; ip addr add 10.1.0.1/24 dev v0
pe() { nsenter -t $PEER -n "$@"; }
pe ip link set lo up; pe ip link set v1 up; pe ip addr add 10.1.0.2/24 dev v1
nrm() { sed -E 's/[0-9]+\.[0-9]{3}ms/Nms/'; }
bb arping -c 2 -I v0 10.1.0.99 2>&1 | nrm; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## arping -w timeout [timeout=30]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
unshare -n sleep 100 & PEER=$!
for i in $(seq 100); do [ "$(readlink /proc/$PEER/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v1 netns $PEER
ip link set v0 up; ip addr add 10.1.0.1/24 dev v0
pe() { nsenter -t $PEER -n "$@"; }
pe ip link set lo up; pe ip link set v1 up; pe ip addr add 10.1.0.2/24 dev v1
nrm() { sed -E 's/[0-9]+\.[0-9]{3}ms/Nms/'; }
bb arping -w 2 -I v0 10.1.0.99 2>&1 | nrm; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## arping -w 0 means none [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
unshare -n sleep 100 & PEER=$!
for i in $(seq 100); do [ "$(readlink /proc/$PEER/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v1 netns $PEER
ip link set v0 up; ip addr add 10.1.0.1/24 dev v0
pe() { nsenter -t $PEER -n "$@"; }
pe ip link set lo up; pe ip link set v1 up; pe ip addr add 10.1.0.2/24 dev v1
nrm() { sed -E 's/[0-9]+\.[0-9]{3}ms/Nms/'; }
bb arping -c 1 -w 0 -I v0 10.1.0.2 2>&1 | nrm; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## arping -f quits on first reply [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
unshare -n sleep 100 & PEER=$!
for i in $(seq 100); do [ "$(readlink /proc/$PEER/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v1 netns $PEER
ip link set v0 up; ip addr add 10.1.0.1/24 dev v0
pe() { nsenter -t $PEER -n "$@"; }
pe ip link set lo up; pe ip link set v1 up; pe ip addr add 10.1.0.2/24 dev v1
nrm() { sed -E 's/[0-9]+\.[0-9]{3}ms/Nms/'; }
bb arping -f -I v0 10.1.0.2 2>&1 | nrm; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## arping -f no reply [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
unshare -n sleep 100 & PEER=$!
for i in $(seq 100); do [ "$(readlink /proc/$PEER/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v1 netns $PEER
ip link set v0 up; ip addr add 10.1.0.1/24 dev v0
pe() { nsenter -t $PEER -n "$@"; }
pe ip link set lo up; pe ip link set v1 up; pe ip addr add 10.1.0.2/24 dev v1
nrm() { sed -E 's/[0-9]+\.[0-9]{3}ms/Nms/'; }
bb arping -f -w 1 -I v0 10.1.0.99 2>&1 | nrm; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## arping -D duplicate [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
unshare -n sleep 100 & PEER=$!
for i in $(seq 100); do [ "$(readlink /proc/$PEER/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v1 netns $PEER
ip link set v0 up; ip addr add 10.1.0.1/24 dev v0
pe() { nsenter -t $PEER -n "$@"; }
pe ip link set lo up; pe ip link set v1 up; pe ip addr add 10.1.0.2/24 dev v1
nrm() { sed -E 's/[0-9]+\.[0-9]{3}ms/Nms/'; }
bb arping -D -c 1 -w 1 -I v0 10.1.0.2 2>&1 | nrm; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## arping -D free [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
unshare -n sleep 100 & PEER=$!
for i in $(seq 100); do [ "$(readlink /proc/$PEER/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v1 netns $PEER
ip link set v0 up; ip addr add 10.1.0.1/24 dev v0
pe() { nsenter -t $PEER -n "$@"; }
pe ip link set lo up; pe ip link set v1 up; pe ip addr add 10.1.0.2/24 dev v1
nrm() { sed -E 's/[0-9]+\.[0-9]{3}ms/Nms/'; }
bb arping -D -c 1 -w 1 -I v0 10.1.0.99 2>&1 | nrm; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## arping -D with source [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
unshare -n sleep 100 & PEER=$!
for i in $(seq 100); do [ "$(readlink /proc/$PEER/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v1 netns $PEER
ip link set v0 up; ip addr add 10.1.0.1/24 dev v0
pe() { nsenter -t $PEER -n "$@"; }
pe ip link set lo up; pe ip link set v1 up; pe ip addr add 10.1.0.2/24 dev v1
nrm() { sed -E 's/[0-9]+\.[0-9]{3}ms/Nms/'; }
bb arping -D -s 10.1.0.1 -c 1 -w 1 -I v0 10.1.0.2 2>&1 | nrm; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## arping -D with a foreign source [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
unshare -n sleep 100 & PEER=$!
for i in $(seq 100); do [ "$(readlink /proc/$PEER/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v1 netns $PEER
ip link set v0 up; ip addr add 10.1.0.1/24 dev v0
pe() { nsenter -t $PEER -n "$@"; }
pe ip link set lo up; pe ip link set v1 up; pe ip addr add 10.1.0.2/24 dev v1
nrm() { sed -E 's/[0-9]+\.[0-9]{3}ms/Nms/'; }
bb arping -D -s 10.1.0.9 -c 1 -w 1 -I v0 10.1.0.2 2>&1 | nrm; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## arping -U [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
unshare -n sleep 100 & PEER=$!
for i in $(seq 100); do [ "$(readlink /proc/$PEER/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v1 netns $PEER
ip link set v0 up; ip addr add 10.1.0.1/24 dev v0
pe() { nsenter -t $PEER -n "$@"; }
pe ip link set lo up; pe ip link set v1 up; pe ip addr add 10.1.0.2/24 dev v1
nrm() { sed -E 's/[0-9]+\.[0-9]{3}ms/Nms/'; }
bb arping -U -c 1 -I v0 10.1.0.1 2>&1 | nrm; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## arping -U with source [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
unshare -n sleep 100 & PEER=$!
for i in $(seq 100); do [ "$(readlink /proc/$PEER/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v1 netns $PEER
ip link set v0 up; ip addr add 10.1.0.1/24 dev v0
pe() { nsenter -t $PEER -n "$@"; }
pe ip link set lo up; pe ip link set v1 up; pe ip addr add 10.1.0.2/24 dev v1
nrm() { sed -E 's/[0-9]+\.[0-9]{3}ms/Nms/'; }
bb arping -U -s 10.1.0.1 -c 1 -I v0 10.1.0.77 2>&1 | nrm; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## arping -U 3 probes [timeout=30]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
unshare -n sleep 100 & PEER=$!
for i in $(seq 100); do [ "$(readlink /proc/$PEER/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v1 netns $PEER
ip link set v0 up; ip addr add 10.1.0.1/24 dev v0
pe() { nsenter -t $PEER -n "$@"; }
pe ip link set lo up; pe ip link set v1 up; pe ip addr add 10.1.0.2/24 dev v1
nrm() { sed -E 's/[0-9]+\.[0-9]{3}ms/Nms/'; }
bb arping -U -c 3 -I v0 10.1.0.1 2>&1 | nrm; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## arping -A [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
unshare -n sleep 100 & PEER=$!
for i in $(seq 100); do [ "$(readlink /proc/$PEER/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v1 netns $PEER
ip link set v0 up; ip addr add 10.1.0.1/24 dev v0
pe() { nsenter -t $PEER -n "$@"; }
pe ip link set lo up; pe ip link set v1 up; pe ip addr add 10.1.0.2/24 dev v1
nrm() { sed -E 's/[0-9]+\.[0-9]{3}ms/Nms/'; }
bb arping -A -c 1 -I v0 10.1.0.2 2>&1 | nrm; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## arping -A -q [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
unshare -n sleep 100 & PEER=$!
for i in $(seq 100); do [ "$(readlink /proc/$PEER/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v1 netns $PEER
ip link set v0 up; ip addr add 10.1.0.1/24 dev v0
pe() { nsenter -t $PEER -n "$@"; }
pe ip link set lo up; pe ip link set v1 up; pe ip addr add 10.1.0.2/24 dev v1
nrm() { sed -E 's/[0-9]+\.[0-9]{3}ms/Nms/'; }
bb arping -A -q -c 1 -I v0 10.1.0.2; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## arping -s [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
unshare -n sleep 100 & PEER=$!
for i in $(seq 100); do [ "$(readlink /proc/$PEER/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v1 netns $PEER
ip link set v0 up; ip addr add 10.1.0.1/24 dev v0
pe() { nsenter -t $PEER -n "$@"; }
pe ip link set lo up; pe ip link set v1 up; pe ip addr add 10.1.0.2/24 dev v1
nrm() { sed -E 's/[0-9]+\.[0-9]{3}ms/Nms/'; }
bb arping -s 10.1.0.1 -c 1 -I v0 10.1.0.2 2>&1 | nrm; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## arping peer asks us [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
unshare -n sleep 100 & PEER=$!
for i in $(seq 100); do [ "$(readlink /proc/$PEER/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v1 netns $PEER
ip link set v0 up; ip addr add 10.1.0.1/24 dev v0
pe() { nsenter -t $PEER -n "$@"; }
pe ip link set lo up; pe ip link set v1 up; pe ip addr add 10.1.0.2/24 dev v1
nrm() { sed -E 's/[0-9]+\.[0-9]{3}ms/Nms/'; }
pe bb arping -c 1 -I v1 10.1.0.1 2>&1 | nrm; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## arping -s not our address [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
unshare -n sleep 100 & PEER=$!
for i in $(seq 100); do [ "$(readlink /proc/$PEER/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v1 netns $PEER
ip link set v0 up; ip addr add 10.1.0.1/24 dev v0
pe() { nsenter -t $PEER -n "$@"; }
pe ip link set lo up; pe ip link set v1 up; pe ip addr add 10.1.0.2/24 dev v1
nrm() { sed -E 's/[0-9]+\.[0-9]{3}ms/Nms/'; }
bb arping -s 10.9.9.9 -c 1 -I v0 10.1.0.2 2>&1 | nrm; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## arping -s bad [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
unshare -n sleep 100 & PEER=$!
for i in $(seq 100); do [ "$(readlink /proc/$PEER/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v1 netns $PEER
ip link set v0 up; ip addr add 10.1.0.1/24 dev v0
pe() { nsenter -t $PEER -n "$@"; }
pe ip link set lo up; pe ip link set v1 up; pe ip addr add 10.1.0.2/24 dev v1
nrm() { sed -E 's/[0-9]+\.[0-9]{3}ms/Nms/'; }
bb arping -s foo -c 1 -I v0 10.1.0.2 2>&1 | nrm; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## arping -b broadcast only [timeout=30]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
unshare -n sleep 100 & PEER=$!
for i in $(seq 100); do [ "$(readlink /proc/$PEER/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v1 netns $PEER
ip link set v0 up; ip addr add 10.1.0.1/24 dev v0
pe() { nsenter -t $PEER -n "$@"; }
pe ip link set lo up; pe ip link set v1 up; pe ip addr add 10.1.0.2/24 dev v1
nrm() { sed -E 's/[0-9]+\.[0-9]{3}ms/Nms/'; }
bb arping -b -c 3 -I v0 10.1.0.2 2>&1 | nrm; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## arping default interface does not exist [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
unshare -n sleep 100 & PEER=$!
for i in $(seq 100); do [ "$(readlink /proc/$PEER/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v1 netns $PEER
ip link set v0 up; ip addr add 10.1.0.1/24 dev v0
pe() { nsenter -t $PEER -n "$@"; }
pe ip link set lo up; pe ip link set v1 up; pe ip addr add 10.1.0.2/24 dev v1
nrm() { sed -E 's/[0-9]+\.[0-9]{3}ms/Nms/'; }
bb arping -c 1 10.1.0.2 2>&1 | nrm; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## arping unknown interface [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
unshare -n sleep 100 & PEER=$!
for i in $(seq 100); do [ "$(readlink /proc/$PEER/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v1 netns $PEER
ip link set v0 up; ip addr add 10.1.0.1/24 dev v0
pe() { nsenter -t $PEER -n "$@"; }
pe ip link set lo up; pe ip link set v1 up; pe ip addr add 10.1.0.2/24 dev v1
nrm() { sed -E 's/[0-9]+\.[0-9]{3}ms/Nms/'; }
bb arping -c 1 -I nosuch0 10.1.0.2 2>&1 | nrm; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## arping interface down [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
unshare -n sleep 100 & PEER=$!
for i in $(seq 100); do [ "$(readlink /proc/$PEER/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v1 netns $PEER
ip link set v0 up; ip addr add 10.1.0.1/24 dev v0
pe() { nsenter -t $PEER -n "$@"; }
pe ip link set lo up; pe ip link set v1 up; pe ip addr add 10.1.0.2/24 dev v1
nrm() { sed -E 's/[0-9]+\.[0-9]{3}ms/Nms/'; }
ip link set v0 down; bb arping -c 1 -I v0 10.1.0.2 2>&1 | nrm; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## arping loopback [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
unshare -n sleep 100 & PEER=$!
for i in $(seq 100); do [ "$(readlink /proc/$PEER/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v1 netns $PEER
ip link set v0 up; ip addr add 10.1.0.1/24 dev v0
pe() { nsenter -t $PEER -n "$@"; }
pe ip link set lo up; pe ip link set v1 up; pe ip addr add 10.1.0.2/24 dev v1
nrm() { sed -E 's/[0-9]+\.[0-9]{3}ms/Nms/'; }
bb arping -c 1 -I lo 127.0.0.1 2>&1 | nrm; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## arping loopback -D [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
unshare -n sleep 100 & PEER=$!
for i in $(seq 100); do [ "$(readlink /proc/$PEER/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v1 netns $PEER
ip link set v0 up; ip addr add 10.1.0.1/24 dev v0
pe() { nsenter -t $PEER -n "$@"; }
pe ip link set lo up; pe ip link set v1 up; pe ip addr add 10.1.0.2/24 dev v1
nrm() { sed -E 's/[0-9]+\.[0-9]{3}ms/Nms/'; }
bb arping -D -c 1 -I lo 127.0.0.1 2>&1 | nrm; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## arping NOARP interface [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
unshare -n sleep 100 & PEER=$!
for i in $(seq 100); do [ "$(readlink /proc/$PEER/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v1 netns $PEER
ip link set v0 up; ip addr add 10.1.0.1/24 dev v0
pe() { nsenter -t $PEER -n "$@"; }
pe ip link set lo up; pe ip link set v1 up; pe ip addr add 10.1.0.2/24 dev v1
nrm() { sed -E 's/[0-9]+\.[0-9]{3}ms/Nms/'; }
ip link set v0 arp off; bb arping -c 1 -I v0 10.1.0.2 2>&1 | nrm; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## arping NOARP -D [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
unshare -n sleep 100 & PEER=$!
for i in $(seq 100); do [ "$(readlink /proc/$PEER/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v1 netns $PEER
ip link set v0 up; ip addr add 10.1.0.1/24 dev v0
pe() { nsenter -t $PEER -n "$@"; }
pe ip link set lo up; pe ip link set v1 up; pe ip addr add 10.1.0.2/24 dev v1
nrm() { sed -E 's/[0-9]+\.[0-9]{3}ms/Nms/'; }
ip link set v0 arp off; bb arping -D -c 1 -I v0 10.1.0.2 2>&1 | nrm; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## arping no ll address [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
unshare -n sleep 100 & PEER=$!
for i in $(seq 100); do [ "$(readlink /proc/$PEER/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v1 netns $PEER
ip link set v0 up; ip addr add 10.1.0.1/24 dev v0
pe() { nsenter -t $PEER -n "$@"; }
pe ip link set lo up; pe ip link set v1 up; pe ip addr add 10.1.0.2/24 dev v1
nrm() { sed -E 's/[0-9]+\.[0-9]{3}ms/Nms/'; }
ip link add t0 type dummy; ip link set t0 up; ip addr add 10.7.0.1/24 dev t0; bb arping -c 1 -w 1 -I t0 10.7.0.9 2>&1 | nrm; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## arping no IP on the interface [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
unshare -n sleep 100 & PEER=$!
for i in $(seq 100); do [ "$(readlink /proc/$PEER/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v1 netns $PEER
ip link set v0 up; ip addr add 10.1.0.1/24 dev v0
pe() { nsenter -t $PEER -n "$@"; }
pe ip link set lo up; pe ip link set v1 up; pe ip addr add 10.1.0.2/24 dev v1
nrm() { sed -E 's/[0-9]+\.[0-9]{3}ms/Nms/'; }
ip addr flush dev v0; bb arping -c 1 -w 1 -I v0 10.1.0.2 2>&1 | nrm; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## arping unresolvable target [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
unshare -n sleep 100 & PEER=$!
for i in $(seq 100); do [ "$(readlink /proc/$PEER/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v1 netns $PEER
ip link set v0 up; ip addr add 10.1.0.1/24 dev v0
pe() { nsenter -t $PEER -n "$@"; }
pe ip link set lo up; pe ip link set v1 up; pe ip addr add 10.1.0.2/24 dev v1
nrm() { sed -E 's/[0-9]+\.[0-9]{3}ms/Nms/'; }
bb arping -c 1 -I v0 no.such.host.invalid 2>&1 | nrm; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## arping target by name [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
unshare -n sleep 100 & PEER=$!
for i in $(seq 100); do [ "$(readlink /proc/$PEER/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v1 netns $PEER
ip link set v0 up; ip addr add 10.1.0.1/24 dev v0
pe() { nsenter -t $PEER -n "$@"; }
pe ip link set lo up; pe ip link set v1 up; pe ip addr add 10.1.0.2/24 dev v1
nrm() { sed -E 's/[0-9]+\.[0-9]{3}ms/Nms/'; }
echo '10.1.0.2 peer' > /tmp/h_$$; unshare -m bash -c 'mount --bind /tmp/h_'$$' /etc/hosts && bb arping -c 1 -I v0 peer' 2>&1 | nrm; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## arping no target [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
unshare -n sleep 100 & PEER=$!
for i in $(seq 100); do [ "$(readlink /proc/$PEER/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v1 netns $PEER
ip link set v0 up; ip addr add 10.1.0.1/24 dev v0
pe() { nsenter -t $PEER -n "$@"; }
pe ip link set lo up; pe ip link set v1 up; pe ip addr add 10.1.0.2/24 dev v1
nrm() { sed -E 's/[0-9]+\.[0-9]{3}ms/Nms/'; }
bb arping -c 1 -I v0 2>&1 | head -3; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## arping two targets [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
unshare -n sleep 100 & PEER=$!
for i in $(seq 100); do [ "$(readlink /proc/$PEER/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v1 netns $PEER
ip link set v0 up; ip addr add 10.1.0.1/24 dev v0
pe() { nsenter -t $PEER -n "$@"; }
pe ip link set lo up; pe ip link set v1 up; pe ip addr add 10.1.0.2/24 dev v1
nrm() { sed -E 's/[0-9]+\.[0-9]{3}ms/Nms/'; }
bb arping -c 1 -I v0 10.1.0.2 10.1.0.3 2>&1 | head -3; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## arping bad count [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
unshare -n sleep 100 & PEER=$!
for i in $(seq 100); do [ "$(readlink /proc/$PEER/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v1 netns $PEER
ip link set v0 up; ip addr add 10.1.0.1/24 dev v0
pe() { nsenter -t $PEER -n "$@"; }
pe ip link set lo up; pe ip link set v1 up; pe ip addr add 10.1.0.2/24 dev v1
nrm() { sed -E 's/[0-9]+\.[0-9]{3}ms/Nms/'; }
bb arping -c x -I v0 10.1.0.2 2>&1 | head -3; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## arping bad timeout [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
unshare -n sleep 100 & PEER=$!
for i in $(seq 100); do [ "$(readlink /proc/$PEER/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v1 netns $PEER
ip link set v0 up; ip addr add 10.1.0.1/24 dev v0
pe() { nsenter -t $PEER -n "$@"; }
pe ip link set lo up; pe ip link set v1 up; pe ip addr add 10.1.0.2/24 dev v1
nrm() { sed -E 's/[0-9]+\.[0-9]{3}ms/Nms/'; }
bb arping -w x -I v0 10.1.0.2 2>&1 | head -3; echo rc=${PIPESTATUS[0]}; bb arping -w -1 -I v0 10.1.0.2 2>&1 | head -3; echo rc=${PIPESTATUS[0]}; bb arping -w 1100 -c 1 -I v0 10.1.0.2 2>&1 | nrm | head -4; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## arping unknown option [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
unshare -n sleep 100 & PEER=$!
for i in $(seq 100); do [ "$(readlink /proc/$PEER/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v1 netns $PEER
ip link set v0 up; ip addr add 10.1.0.1/24 dev v0
pe() { nsenter -t $PEER -n "$@"; }
pe ip link set lo up; pe ip link set v1 up; pe ip addr add 10.1.0.2/24 dev v1
nrm() { sed -E 's/[0-9]+\.[0-9]{3}ms/Nms/'; }
bb arping -z 10.1.0.2 2>&1 | head -3; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## arping SIGINT prints the summary [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
unshare -n sleep 100 & PEER=$!
for i in $(seq 100); do [ "$(readlink /proc/$PEER/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v1 netns $PEER
ip link set v0 up; ip addr add 10.1.0.1/24 dev v0
pe() { nsenter -t $PEER -n "$@"; }
pe ip link set lo up; pe ip link set v1 up; pe ip addr add 10.1.0.2/24 dev v1
nrm() { sed -E 's/[0-9]+\.[0-9]{3}ms/Nms/'; }
bb arping -I v0 10.1.0.99 > out.txt 2>&1 & P=$!; sleep 0.4; kill -INT $P; wait $P; echo rc=$?; nrm < out.txt; rm -f out.txt
EOF_INNER
unshare -rn bash t_inner.sh
## arping SIGINT after a reply [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
unshare -n sleep 100 & PEER=$!
for i in $(seq 100); do [ "$(readlink /proc/$PEER/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v1 netns $PEER
ip link set v0 up; ip addr add 10.1.0.1/24 dev v0
pe() { nsenter -t $PEER -n "$@"; }
pe ip link set lo up; pe ip link set v1 up; pe ip addr add 10.1.0.2/24 dev v1
nrm() { sed -E 's/[0-9]+\.[0-9]{3}ms/Nms/'; }
bb arping -I v0 10.1.0.2 > out.txt 2>&1 & P=$!; sleep 0.4; kill -INT $P; wait $P; echo rc=$?; nrm < out.txt; rm -f out.txt
EOF_INNER
unshare -rn bash t_inner.sh
## arping SIGINT -q [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
unshare -n sleep 100 & PEER=$!
for i in $(seq 100); do [ "$(readlink /proc/$PEER/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v1 netns $PEER
ip link set v0 up; ip addr add 10.1.0.1/24 dev v0
pe() { nsenter -t $PEER -n "$@"; }
pe ip link set lo up; pe ip link set v1 up; pe ip addr add 10.1.0.2/24 dev v1
nrm() { sed -E 's/[0-9]+\.[0-9]{3}ms/Nms/'; }
bb arping -q -I v0 10.1.0.2 > out.txt 2>&1 & P=$!; sleep 0.4; kill -INT $P; wait $P; echo rc=$?; cat out.txt; rm -f out.txt
EOF_INNER
unshare -rn bash t_inner.sh
## arping SIGTERM kills [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
unshare -n sleep 100 & PEER=$!
for i in $(seq 100); do [ "$(readlink /proc/$PEER/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v1 netns $PEER
ip link set v0 up; ip addr add 10.1.0.1/24 dev v0
pe() { nsenter -t $PEER -n "$@"; }
pe ip link set lo up; pe ip link set v1 up; pe ip addr add 10.1.0.2/24 dev v1
nrm() { sed -E 's/[0-9]+\.[0-9]{3}ms/Nms/'; }
bb arping -I v0 10.1.0.99 > out.txt 2>&1 & P=$!; sleep 0.4; kill -TERM $P; wait $P; echo rc=$?; nrm < out.txt; rm -f out.txt
EOF_INNER
unshare -rn bash t_inner.sh
## arping unsolicited reply seen [timeout=30]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
unshare -n sleep 100 & PEER=$!
for i in $(seq 100); do [ "$(readlink /proc/$PEER/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v1 netns $PEER
ip link set v0 up; ip addr add 10.1.0.1/24 dev v0
pe() { nsenter -t $PEER -n "$@"; }
pe ip link set lo up; pe ip link set v1 up; pe ip addr add 10.1.0.2/24 dev v1
nrm() { sed -E 's/[0-9]+\.[0-9]{3}ms/Nms/'; }
python3 - <<'EOP'
import socket, struct, time, subprocess, os
# send an ARP reply nobody asked for, while arping listens
bb = os.environ['BB_LINKS'] + '/arping'
p = subprocess.Popen([bb, '-I', 'v0', '-w', '3', '10.1.0.99'], stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
time.sleep(0.5)
s = socket.socket(socket.AF_PACKET, socket.SOCK_RAW)
s.bind(('v0', 0))
mac = bytes.fromhex('0200000000aa')
me = bytes.fromhex('020000000001')
pkt = me + mac + b'\x08\x06' + struct.pack('>HHBBH', 1, 0x800, 6, 4, 2) + mac + bytes([10,1,0,99]) + me + bytes([10,1,0,1])
s.send(pkt)
out = p.communicate()[0].decode()
import re
print(re.sub(r'[0-9]+\.[0-9]{3}ms', 'Nms', out))
print('rc', p.returncode)
EOP
EOF_INNER
unshare -rn bash t_inner.sh
