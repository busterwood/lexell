## zcip -f -q [timeout=60]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
unshare -n sleep 200 & PEER=$!
for i in $(seq 100); do [ "$(readlink /proc/$PEER/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v1 netns $PEER
ip link set v0 up
pe() { nsenter -t $PEER -n "$@"; }
pe ip link set lo up; pe ip link set v1 up
cat > s.sh <<'EOS'
#!/bin/sh
echo "script $1 $interface ${ip:-noip}" >> log.txt
[ -n "$ZFAIL" ] && [ "$1" = "$ZFAIL" ] && exit 3
if [ "$1" = config ] && [ -n "$ZCFG" ]; then ip addr add $ip/16 dev $interface; fi
exit 0
EOS
chmod +x s.sh
bb zcip -f -q v0 ./s.sh; echo rc=$?; cat log.txt
EOF_INNER
unshare -rn bash t_inner.sh
## zcip -f -q twice gives the same address [timeout=90]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
unshare -n sleep 200 & PEER=$!
for i in $(seq 100); do [ "$(readlink /proc/$PEER/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v1 netns $PEER
ip link set v0 up
pe() { nsenter -t $PEER -n "$@"; }
pe ip link set lo up; pe ip link set v1 up
cat > s.sh <<'EOS'
#!/bin/sh
echo "script $1 $interface ${ip:-noip}" >> log.txt
[ -n "$ZFAIL" ] && [ "$1" = "$ZFAIL" ] && exit 3
if [ "$1" = config ] && [ -n "$ZCFG" ]; then ip addr add $ip/16 dev $interface; fi
exit 0
EOS
chmod +x s.sh
bb zcip -f -q v0 ./s.sh >/dev/null; cp log.txt l1.txt; : > log.txt; bb zcip -f -q v0 ./s.sh > /dev/null; cmp l1.txt log.txt && echo same
EOF_INNER
unshare -rn bash t_inner.sh
## zcip -r requested address [timeout=60]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
unshare -n sleep 200 & PEER=$!
for i in $(seq 100); do [ "$(readlink /proc/$PEER/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v1 netns $PEER
ip link set v0 up
pe() { nsenter -t $PEER -n "$@"; }
pe ip link set lo up; pe ip link set v1 up
cat > s.sh <<'EOS'
#!/bin/sh
echo "script $1 $interface ${ip:-noip}" >> log.txt
[ -n "$ZFAIL" ] && [ "$1" = "$ZFAIL" ] && exit 3
if [ "$1" = config ] && [ -n "$ZCFG" ]; then ip addr add $ip/16 dev $interface; fi
exit 0
EOS
chmod +x s.sh
bb zcip -f -q -r 169.254.7.7 v0 ./s.sh; echo rc=$?; cat log.txt
EOF_INNER
unshare -rn bash t_inner.sh
## zcip -l other network [timeout=60]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
unshare -n sleep 200 & PEER=$!
for i in $(seq 100); do [ "$(readlink /proc/$PEER/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v1 netns $PEER
ip link set v0 up
pe() { nsenter -t $PEER -n "$@"; }
pe ip link set lo up; pe ip link set v1 up
cat > s.sh <<'EOS'
#!/bin/sh
echo "script $1 $interface ${ip:-noip}" >> log.txt
[ -n "$ZFAIL" ] && [ "$1" = "$ZFAIL" ] && exit 3
if [ "$1" = config ] && [ -n "$ZCFG" ]; then ip addr add $ip/16 dev $interface; fi
exit 0
EOS
chmod +x s.sh
bb zcip -f -q -l 10.20.0.0 v0 ./s.sh; echo rc=$?; cat log.txt
EOF_INNER
unshare -rn bash t_inner.sh
## zcip -v implies -f [timeout=60]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
unshare -n sleep 200 & PEER=$!
for i in $(seq 100); do [ "$(readlink /proc/$PEER/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v1 netns $PEER
ip link set v0 up
pe() { nsenter -t $PEER -n "$@"; }
pe ip link set lo up; pe ip link set v1 up
cat > s.sh <<'EOS'
#!/bin/sh
echo "script $1 $interface ${ip:-noip}" >> log.txt
[ -n "$ZFAIL" ] && [ "$1" = "$ZFAIL" ] && exit 3
if [ "$1" = config ] && [ -n "$ZCFG" ]; then ip addr add $ip/16 dev $interface; fi
exit 0
EOS
chmod +x s.sh
bb zcip -q -v v0 ./s.sh; echo rc=$?; cat log.txt
EOF_INNER
unshare -rn bash t_inner.sh
## zcip -vv [timeout=60]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
unshare -n sleep 200 & PEER=$!
for i in $(seq 100); do [ "$(readlink /proc/$PEER/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v1 netns $PEER
ip link set v0 up
pe() { nsenter -t $PEER -n "$@"; }
pe ip link set lo up; pe ip link set v1 up
cat > s.sh <<'EOS'
#!/bin/sh
echo "script $1 $interface ${ip:-noip}" >> log.txt
[ -n "$ZFAIL" ] && [ "$1" = "$ZFAIL" ] && exit 3
if [ "$1" = config ] && [ -n "$ZCFG" ]; then ip addr add $ip/16 dev $interface; fi
exit 0
EOS
chmod +x s.sh
bb zcip -q -vv v0 ./s.sh; echo rc=$?; cat log.txt
EOF_INNER
unshare -rn bash t_inner.sh
## zcip bad -l [timeout=60]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
unshare -n sleep 200 & PEER=$!
for i in $(seq 100); do [ "$(readlink /proc/$PEER/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v1 netns $PEER
ip link set v0 up
pe() { nsenter -t $PEER -n "$@"; }
pe ip link set lo up; pe ip link set v1 up
cat > s.sh <<'EOS'
#!/bin/sh
echo "script $1 $interface ${ip:-noip}" >> log.txt
[ -n "$ZFAIL" ] && [ "$1" = "$ZFAIL" ] && exit 3
if [ "$1" = config ] && [ -n "$ZCFG" ]; then ip addr add $ip/16 dev $interface; fi
exit 0
EOS
chmod +x s.sh
bb zcip -f -q -l 10.20.30.40 v0 ./s.sh 2>&1; echo rc=$?; bb zcip -f -q -l nonsense v0 ./s.sh 2>&1; echo rc=$?; bb zcip -f -q -l 10.20.0.1 v0 ./s.sh 2>&1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## zcip bad -r [timeout=60]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
unshare -n sleep 200 & PEER=$!
for i in $(seq 100); do [ "$(readlink /proc/$PEER/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v1 netns $PEER
ip link set v0 up
pe() { nsenter -t $PEER -n "$@"; }
pe ip link set lo up; pe ip link set v1 up
cat > s.sh <<'EOS'
#!/bin/sh
echo "script $1 $interface ${ip:-noip}" >> log.txt
[ -n "$ZFAIL" ] && [ "$1" = "$ZFAIL" ] && exit 3
if [ "$1" = config ] && [ -n "$ZCFG" ]; then ip addr add $ip/16 dev $interface; fi
exit 0
EOS
chmod +x s.sh
bb zcip -f -q -r 10.20.30.40 v0 ./s.sh 2>&1; echo rc=$?; bb zcip -f -q -r nonsense v0 ./s.sh 2>&1; echo rc=$?; bb zcip -f -q -r 169.253.1.1 v0 ./s.sh 2>&1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## zcip -r in another -l net [timeout=60]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
unshare -n sleep 200 & PEER=$!
for i in $(seq 100); do [ "$(readlink /proc/$PEER/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v1 netns $PEER
ip link set v0 up
pe() { nsenter -t $PEER -n "$@"; }
pe ip link set lo up; pe ip link set v1 up
cat > s.sh <<'EOS'
#!/bin/sh
echo "script $1 $interface ${ip:-noip}" >> log.txt
[ -n "$ZFAIL" ] && [ "$1" = "$ZFAIL" ] && exit 3
if [ "$1" = config ] && [ -n "$ZCFG" ]; then ip addr add $ip/16 dev $interface; fi
exit 0
EOS
chmod +x s.sh
bb zcip -f -q -l 10.20.0.0 -r 10.20.9.9 v0 ./s.sh; echo rc=$?; cat log.txt
EOF_INNER
unshare -rn bash t_inner.sh
## zcip wrong arg count [timeout=60]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
unshare -n sleep 200 & PEER=$!
for i in $(seq 100); do [ "$(readlink /proc/$PEER/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v1 netns $PEER
ip link set v0 up
pe() { nsenter -t $PEER -n "$@"; }
pe ip link set lo up; pe ip link set v1 up
cat > s.sh <<'EOS'
#!/bin/sh
echo "script $1 $interface ${ip:-noip}" >> log.txt
[ -n "$ZFAIL" ] && [ "$1" = "$ZFAIL" ] && exit 3
if [ "$1" = config ] && [ -n "$ZCFG" ]; then ip addr add $ip/16 dev $interface; fi
exit 0
EOS
chmod +x s.sh
bb zcip -f v0 2>&1 | head -3; echo rc=${PIPESTATUS[0]}; bb zcip -f v0 ./s.sh extra 2>&1 | head -3; echo rc=${PIPESTATUS[0]}; bb zcip 2>&1 | head -3; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## zcip missing script [timeout=60]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
unshare -n sleep 200 & PEER=$!
for i in $(seq 100); do [ "$(readlink /proc/$PEER/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v1 netns $PEER
ip link set v0 up
pe() { nsenter -t $PEER -n "$@"; }
pe ip link set lo up; pe ip link set v1 up
cat > s.sh <<'EOS'
#!/bin/sh
echo "script $1 $interface ${ip:-noip}" >> log.txt
[ -n "$ZFAIL" ] && [ "$1" = "$ZFAIL" ] && exit 3
if [ "$1" = config ] && [ -n "$ZCFG" ]; then ip addr add $ip/16 dev $interface; fi
exit 0
EOS
chmod +x s.sh
bb zcip -f -q v0 ./nosuch.sh 2>&1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## zcip init fails [timeout=60]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
unshare -n sleep 200 & PEER=$!
for i in $(seq 100); do [ "$(readlink /proc/$PEER/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v1 netns $PEER
ip link set v0 up
pe() { nsenter -t $PEER -n "$@"; }
pe ip link set lo up; pe ip link set v1 up
cat > s.sh <<'EOS'
#!/bin/sh
echo "script $1 $interface ${ip:-noip}" >> log.txt
[ -n "$ZFAIL" ] && [ "$1" = "$ZFAIL" ] && exit 3
if [ "$1" = config ] && [ -n "$ZCFG" ]; then ip addr add $ip/16 dev $interface; fi
exit 0
EOS
chmod +x s.sh
ZFAIL=init bb zcip -f -q v0 ./s.sh 2>&1; echo rc=$?; cat log.txt
EOF_INNER
unshare -rn bash t_inner.sh
## zcip config fails [timeout=60]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
unshare -n sleep 200 & PEER=$!
for i in $(seq 100); do [ "$(readlink /proc/$PEER/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v1 netns $PEER
ip link set v0 up
pe() { nsenter -t $PEER -n "$@"; }
pe ip link set lo up; pe ip link set v1 up
cat > s.sh <<'EOS'
#!/bin/sh
echo "script $1 $interface ${ip:-noip}" >> log.txt
[ -n "$ZFAIL" ] && [ "$1" = "$ZFAIL" ] && exit 3
if [ "$1" = config ] && [ -n "$ZCFG" ]; then ip addr add $ip/16 dev $interface; fi
exit 0
EOS
chmod +x s.sh
ZFAIL=config bb zcip -f -q v0 ./s.sh 2>&1; echo rc=$?; cat log.txt
EOF_INNER
unshare -rn bash t_inner.sh
## zcip unknown interface [timeout=60]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
unshare -n sleep 200 & PEER=$!
for i in $(seq 100); do [ "$(readlink /proc/$PEER/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v1 netns $PEER
ip link set v0 up
pe() { nsenter -t $PEER -n "$@"; }
pe ip link set lo up; pe ip link set v1 up
cat > s.sh <<'EOS'
#!/bin/sh
echo "script $1 $interface ${ip:-noip}" >> log.txt
[ -n "$ZFAIL" ] && [ "$1" = "$ZFAIL" ] && exit 3
if [ "$1" = config ] && [ -n "$ZCFG" ]; then ip addr add $ip/16 dev $interface; fi
exit 0
EOS
chmod +x s.sh
bb zcip -f -q nosuch0 ./s.sh 2>&1; echo rc=$?; cat log.txt
EOF_INNER
unshare -rn bash t_inner.sh
## zcip LOGGING=none [timeout=60]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
unshare -n sleep 200 & PEER=$!
for i in $(seq 100); do [ "$(readlink /proc/$PEER/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v1 netns $PEER
ip link set v0 up
pe() { nsenter -t $PEER -n "$@"; }
pe ip link set lo up; pe ip link set v1 up
cat > s.sh <<'EOS'
#!/bin/sh
echo "script $1 $interface ${ip:-noip}" >> log.txt
[ -n "$ZFAIL" ] && [ "$1" = "$ZFAIL" ] && exit 3
if [ "$1" = config ] && [ -n "$ZCFG" ]; then ip addr add $ip/16 dev $interface; fi
exit 0
EOS
chmod +x s.sh
LOGGING=none bb zcip -f -q v0 ./s.sh 2>&1; echo rc=$?; cat log.txt
EOF_INNER
unshare -rn bash t_inner.sh
## zcip LOGGING=syslog [timeout=60]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
unshare -n sleep 200 & PEER=$!
for i in $(seq 100); do [ "$(readlink /proc/$PEER/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v1 netns $PEER
ip link set v0 up
pe() { nsenter -t $PEER -n "$@"; }
pe ip link set lo up; pe ip link set v1 up
cat > s.sh <<'EOS'
#!/bin/sh
echo "script $1 $interface ${ip:-noip}" >> log.txt
[ -n "$ZFAIL" ] && [ "$1" = "$ZFAIL" ] && exit 3
if [ "$1" = config ] && [ -n "$ZCFG" ]; then ip addr add $ip/16 dev $interface; fi
exit 0
EOS
chmod +x s.sh
LOGGING=syslog bb zcip -f -q v0 ./s.sh 2>&1; echo rc=$?; cat log.txt
EOF_INNER
unshare -rn bash t_inner.sh
## zcip config sees the ip variable [timeout=60]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
unshare -n sleep 200 & PEER=$!
for i in $(seq 100); do [ "$(readlink /proc/$PEER/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v1 netns $PEER
ip link set v0 up
pe() { nsenter -t $PEER -n "$@"; }
pe ip link set lo up; pe ip link set v1 up
cat > s.sh <<'EOS'
#!/bin/sh
echo "script $1 $interface ${ip:-noip}" >> log.txt
[ -n "$ZFAIL" ] && [ "$1" = "$ZFAIL" ] && exit 3
if [ "$1" = config ] && [ -n "$ZCFG" ]; then ip addr add $ip/16 dev $interface; fi
exit 0
EOS
chmod +x s.sh
ZCFG=1 bb zcip -f -q v0 ./s.sh; echo rc=$?; cat log.txt; ip -4 -o addr show dev v0 | awk '{print $4}'
EOF_INNER
unshare -rn bash t_inner.sh
## zcip probe conflict picks a new address [timeout=90]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
unshare -n sleep 200 & PEER=$!
for i in $(seq 100); do [ "$(readlink /proc/$PEER/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v1 netns $PEER
ip link set v0 up
pe() { nsenter -t $PEER -n "$@"; }
pe ip link set lo up; pe ip link set v1 up
cat > s.sh <<'EOS'
#!/bin/sh
echo "script $1 $interface ${ip:-noip}" >> log.txt
[ -n "$ZFAIL" ] && [ "$1" = "$ZFAIL" ] && exit 3
if [ "$1" = config ] && [ -n "$ZCFG" ]; then ip addr add $ip/16 dev $interface; fi
exit 0
EOS
chmod +x s.sh
cat > peer.py <<'EOP'
import socket, struct, sys, time, os
mode = sys.argv[1]            # claim-first: answer the first probe; claim-after: claim the address after it was announced
s = socket.socket(socket.AF_PACKET, socket.SOCK_RAW, socket.htons(0x0806))
s.bind(('v1', 0)); s.settimeout(30)
mymac = bytes.fromhex('020000000002')
def arp(op, sha, spa, tha, tpa, dst):
    return dst + mymac + b'\x08\x06' + struct.pack('>HHBBH', 1, 0x800, 6, 4, op) + sha + spa + tha + tpa
seen = 0
announced = 0
claims = int(sys.argv[2]) if len(sys.argv) > 2 else 1
while True:
    try: d = s.recv(2048)
    except socket.timeout: break
    if d[6:12] == mymac: continue
    op = struct.unpack('>H', d[20:22])[0]
    sha, spa, tpa = d[22:28], d[28:32], d[38:42]
    if mode == 'claim-first' and spa == b'\0\0\0\0' and claims > 0:
        claims -= 1
        print('claim', '.'.join(map(str, tpa)), flush=True)
        s.send(arp(2, mymac, tpa, sha, spa, sha))
    elif mode == 'claim-after' and spa == tpa and spa != b'\0\0\0\0':
        announced += 1
        if announced == 3 and claims > 0:
            claims -= 1
            time.sleep(0.5)
            print('conflict', '.'.join(map(str, tpa)), flush=True)
            s.send(arp(1, mymac, tpa, b'\0'*6, tpa, b'\xff'*6))
            if len(sys.argv) > 3: time.sleep(1); s.send(arp(1, mymac, tpa, b'\0'*6, tpa, b'\xff'*6))
    elif mode == 'probe-in' and spa == b'\0\0\0\0' and False:
        pass
EOP
pe python3 peer.py claim-first 1 > peer.log & sleep 0.5; bb zcip -f -q v0 ./s.sh 2>&1; echo rc=$?; cat log.txt; cat peer.log
EOF_INNER
unshare -rn bash t_inner.sh
## zcip two probe conflicts [timeout=90]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
unshare -n sleep 200 & PEER=$!
for i in $(seq 100); do [ "$(readlink /proc/$PEER/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v1 netns $PEER
ip link set v0 up
pe() { nsenter -t $PEER -n "$@"; }
pe ip link set lo up; pe ip link set v1 up
cat > s.sh <<'EOS'
#!/bin/sh
echo "script $1 $interface ${ip:-noip}" >> log.txt
[ -n "$ZFAIL" ] && [ "$1" = "$ZFAIL" ] && exit 3
if [ "$1" = config ] && [ -n "$ZCFG" ]; then ip addr add $ip/16 dev $interface; fi
exit 0
EOS
chmod +x s.sh
cat > peer.py <<'EOP'
import socket, struct, sys, time, os
mode = sys.argv[1]            # claim-first: answer the first probe; claim-after: claim the address after it was announced
s = socket.socket(socket.AF_PACKET, socket.SOCK_RAW, socket.htons(0x0806))
s.bind(('v1', 0)); s.settimeout(30)
mymac = bytes.fromhex('020000000002')
def arp(op, sha, spa, tha, tpa, dst):
    return dst + mymac + b'\x08\x06' + struct.pack('>HHBBH', 1, 0x800, 6, 4, op) + sha + spa + tha + tpa
seen = 0
announced = 0
claims = int(sys.argv[2]) if len(sys.argv) > 2 else 1
while True:
    try: d = s.recv(2048)
    except socket.timeout: break
    if d[6:12] == mymac: continue
    op = struct.unpack('>H', d[20:22])[0]
    sha, spa, tpa = d[22:28], d[28:32], d[38:42]
    if mode == 'claim-first' and spa == b'\0\0\0\0' and claims > 0:
        claims -= 1
        print('claim', '.'.join(map(str, tpa)), flush=True)
        s.send(arp(2, mymac, tpa, sha, spa, sha))
    elif mode == 'claim-after' and spa == tpa and spa != b'\0\0\0\0':
        announced += 1
        if announced == 3 and claims > 0:
            claims -= 1
            time.sleep(0.5)
            print('conflict', '.'.join(map(str, tpa)), flush=True)
            s.send(arp(1, mymac, tpa, b'\0'*6, tpa, b'\xff'*6))
            if len(sys.argv) > 3: time.sleep(1); s.send(arp(1, mymac, tpa, b'\0'*6, tpa, b'\xff'*6))
    elif mode == 'probe-in' and spa == b'\0\0\0\0' and False:
        pass
EOP
pe python3 peer.py claim-first 2 > peer.log & sleep 0.5; bb zcip -f -q v0 ./s.sh 2>&1; echo rc=$?; cat log.txt; cat peer.log
EOF_INNER
unshare -rn bash t_inner.sh
## zcip -r conflict [timeout=90]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
unshare -n sleep 200 & PEER=$!
for i in $(seq 100); do [ "$(readlink /proc/$PEER/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v1 netns $PEER
ip link set v0 up
pe() { nsenter -t $PEER -n "$@"; }
pe ip link set lo up; pe ip link set v1 up
cat > s.sh <<'EOS'
#!/bin/sh
echo "script $1 $interface ${ip:-noip}" >> log.txt
[ -n "$ZFAIL" ] && [ "$1" = "$ZFAIL" ] && exit 3
if [ "$1" = config ] && [ -n "$ZCFG" ]; then ip addr add $ip/16 dev $interface; fi
exit 0
EOS
chmod +x s.sh
cat > peer.py <<'EOP'
import socket, struct, sys, time, os
mode = sys.argv[1]            # claim-first: answer the first probe; claim-after: claim the address after it was announced
s = socket.socket(socket.AF_PACKET, socket.SOCK_RAW, socket.htons(0x0806))
s.bind(('v1', 0)); s.settimeout(30)
mymac = bytes.fromhex('020000000002')
def arp(op, sha, spa, tha, tpa, dst):
    return dst + mymac + b'\x08\x06' + struct.pack('>HHBBH', 1, 0x800, 6, 4, op) + sha + spa + tha + tpa
seen = 0
announced = 0
claims = int(sys.argv[2]) if len(sys.argv) > 2 else 1
while True:
    try: d = s.recv(2048)
    except socket.timeout: break
    if d[6:12] == mymac: continue
    op = struct.unpack('>H', d[20:22])[0]
    sha, spa, tpa = d[22:28], d[28:32], d[38:42]
    if mode == 'claim-first' and spa == b'\0\0\0\0' and claims > 0:
        claims -= 1
        print('claim', '.'.join(map(str, tpa)), flush=True)
        s.send(arp(2, mymac, tpa, sha, spa, sha))
    elif mode == 'claim-after' and spa == tpa and spa != b'\0\0\0\0':
        announced += 1
        if announced == 3 and claims > 0:
            claims -= 1
            time.sleep(0.5)
            print('conflict', '.'.join(map(str, tpa)), flush=True)
            s.send(arp(1, mymac, tpa, b'\0'*6, tpa, b'\xff'*6))
            if len(sys.argv) > 3: time.sleep(1); s.send(arp(1, mymac, tpa, b'\0'*6, tpa, b'\xff'*6))
    elif mode == 'probe-in' and spa == b'\0\0\0\0' and False:
        pass
EOP
pe python3 peer.py claim-first 1 > peer.log & sleep 0.5; bb zcip -f -q -r 169.254.7.7 v0 ./s.sh 2>&1; echo rc=$?; cat log.txt; cat peer.log
EOF_INNER
unshare -rn bash t_inner.sh
## zcip monitor mode defends [timeout=90]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
unshare -n sleep 200 & PEER=$!
for i in $(seq 100); do [ "$(readlink /proc/$PEER/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v1 netns $PEER
ip link set v0 up
pe() { nsenter -t $PEER -n "$@"; }
pe ip link set lo up; pe ip link set v1 up
cat > s.sh <<'EOS'
#!/bin/sh
echo "script $1 $interface ${ip:-noip}" >> log.txt
[ -n "$ZFAIL" ] && [ "$1" = "$ZFAIL" ] && exit 3
if [ "$1" = config ] && [ -n "$ZCFG" ]; then ip addr add $ip/16 dev $interface; fi
exit 0
EOS
chmod +x s.sh
cat > peer.py <<'EOP'
import socket, struct, sys, time, os
mode = sys.argv[1]            # claim-first: answer the first probe; claim-after: claim the address after it was announced
s = socket.socket(socket.AF_PACKET, socket.SOCK_RAW, socket.htons(0x0806))
s.bind(('v1', 0)); s.settimeout(30)
mymac = bytes.fromhex('020000000002')
def arp(op, sha, spa, tha, tpa, dst):
    return dst + mymac + b'\x08\x06' + struct.pack('>HHBBH', 1, 0x800, 6, 4, op) + sha + spa + tha + tpa
seen = 0
announced = 0
claims = int(sys.argv[2]) if len(sys.argv) > 2 else 1
while True:
    try: d = s.recv(2048)
    except socket.timeout: break
    if d[6:12] == mymac: continue
    op = struct.unpack('>H', d[20:22])[0]
    sha, spa, tpa = d[22:28], d[28:32], d[38:42]
    if mode == 'claim-first' and spa == b'\0\0\0\0' and claims > 0:
        claims -= 1
        print('claim', '.'.join(map(str, tpa)), flush=True)
        s.send(arp(2, mymac, tpa, sha, spa, sha))
    elif mode == 'claim-after' and spa == tpa and spa != b'\0\0\0\0':
        announced += 1
        if announced == 3 and claims > 0:
            claims -= 1
            time.sleep(0.5)
            print('conflict', '.'.join(map(str, tpa)), flush=True)
            s.send(arp(1, mymac, tpa, b'\0'*6, tpa, b'\xff'*6))
            if len(sys.argv) > 3: time.sleep(1); s.send(arp(1, mymac, tpa, b'\0'*6, tpa, b'\xff'*6))
    elif mode == 'probe-in' and spa == b'\0\0\0\0' and False:
        pass
EOP
pe python3 peer.py claim-after 1 > peer.log & sleep 0.5; bb zcip -f v0 ./s.sh > out.txt 2>&1 & Z=$!; sleep 17; kill $Z; wait $Z; echo rc=$?; cat out.txt log.txt; cat peer.log
EOF_INNER
unshare -rn bash t_inner.sh
## zcip monitor mode gives up after a second conflict [timeout=90]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
unshare -n sleep 200 & PEER=$!
for i in $(seq 100); do [ "$(readlink /proc/$PEER/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v1 netns $PEER
ip link set v0 up
pe() { nsenter -t $PEER -n "$@"; }
pe ip link set lo up; pe ip link set v1 up
cat > s.sh <<'EOS'
#!/bin/sh
echo "script $1 $interface ${ip:-noip}" >> log.txt
[ -n "$ZFAIL" ] && [ "$1" = "$ZFAIL" ] && exit 3
if [ "$1" = config ] && [ -n "$ZCFG" ]; then ip addr add $ip/16 dev $interface; fi
exit 0
EOS
chmod +x s.sh
cat > peer.py <<'EOP'
import socket, struct, sys, time, os
mode = sys.argv[1]            # claim-first: answer the first probe; claim-after: claim the address after it was announced
s = socket.socket(socket.AF_PACKET, socket.SOCK_RAW, socket.htons(0x0806))
s.bind(('v1', 0)); s.settimeout(30)
mymac = bytes.fromhex('020000000002')
def arp(op, sha, spa, tha, tpa, dst):
    return dst + mymac + b'\x08\x06' + struct.pack('>HHBBH', 1, 0x800, 6, 4, op) + sha + spa + tha + tpa
seen = 0
announced = 0
claims = int(sys.argv[2]) if len(sys.argv) > 2 else 1
while True:
    try: d = s.recv(2048)
    except socket.timeout: break
    if d[6:12] == mymac: continue
    op = struct.unpack('>H', d[20:22])[0]
    sha, spa, tpa = d[22:28], d[28:32], d[38:42]
    if mode == 'claim-first' and spa == b'\0\0\0\0' and claims > 0:
        claims -= 1
        print('claim', '.'.join(map(str, tpa)), flush=True)
        s.send(arp(2, mymac, tpa, sha, spa, sha))
    elif mode == 'claim-after' and spa == tpa and spa != b'\0\0\0\0':
        announced += 1
        if announced == 3 and claims > 0:
            claims -= 1
            time.sleep(0.5)
            print('conflict', '.'.join(map(str, tpa)), flush=True)
            s.send(arp(1, mymac, tpa, b'\0'*6, tpa, b'\xff'*6))
            if len(sys.argv) > 3: time.sleep(1); s.send(arp(1, mymac, tpa, b'\0'*6, tpa, b'\xff'*6))
    elif mode == 'probe-in' and spa == b'\0\0\0\0' and False:
        pass
EOP
pe python3 peer.py claim-after 1 2 > peer.log & sleep 0.5; bb zcip -f v0 ./s.sh > out.txt 2>&1 & Z=$!; sleep 22; kill $Z; wait $Z; echo rc=$?; cat out.txt log.txt | sed -E 's/169\.254\.[0-9]+\.[0-9]+/ADDR/g' | sort | uniq -c; cat peer.log | head -2
EOF_INNER
unshare -rn bash t_inner.sh
## zcip interface goes down [timeout=90]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
unshare -n sleep 200 & PEER=$!
for i in $(seq 100); do [ "$(readlink /proc/$PEER/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v1 netns $PEER
ip link set v0 up
pe() { nsenter -t $PEER -n "$@"; }
pe ip link set lo up; pe ip link set v1 up
cat > s.sh <<'EOS'
#!/bin/sh
echo "script $1 $interface ${ip:-noip}" >> log.txt
[ -n "$ZFAIL" ] && [ "$1" = "$ZFAIL" ] && exit 3
if [ "$1" = config ] && [ -n "$ZCFG" ]; then ip addr add $ip/16 dev $interface; fi
exit 0
EOS
chmod +x s.sh
bb zcip -f v0 ./s.sh > out.txt 2>&1 & Z=$!; sleep 14; ip link set v0 down; wait $Z; echo rc=$?; cat out.txt log.txt
EOF_INNER
unshare -rn bash t_inner.sh
## zcip interface goes down while probing [timeout=90]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
unshare -n sleep 200 & PEER=$!
for i in $(seq 100); do [ "$(readlink /proc/$PEER/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v1 netns $PEER
ip link set v0 up
pe() { nsenter -t $PEER -n "$@"; }
pe ip link set lo up; pe ip link set v1 up
cat > s.sh <<'EOS'
#!/bin/sh
echo "script $1 $interface ${ip:-noip}" >> log.txt
[ -n "$ZFAIL" ] && [ "$1" = "$ZFAIL" ] && exit 3
if [ "$1" = config ] && [ -n "$ZCFG" ]; then ip addr add $ip/16 dev $interface; fi
exit 0
EOS
chmod +x s.sh
bb zcip -f v0 ./s.sh > out.txt 2>&1 & Z=$!; sleep 1.5; ip link set v0 down; sleep 3; kill $Z 2>/dev/null; wait $Z; echo rc=$?; cat out.txt log.txt
EOF_INNER
unshare -rn bash t_inner.sh
## zcip daemon mode [timeout=90]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
unshare -n sleep 200 & PEER=$!
for i in $(seq 100); do [ "$(readlink /proc/$PEER/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v1 netns $PEER
ip link set v0 up
pe() { nsenter -t $PEER -n "$@"; }
pe ip link set lo up; pe ip link set v1 up
cat > s.sh <<'EOS'
#!/bin/sh
echo "script $1 $interface ${ip:-noip}" >> log.txt
[ -n "$ZFAIL" ] && [ "$1" = "$ZFAIL" ] && exit 3
if [ "$1" = config ] && [ -n "$ZCFG" ]; then ip addr add $ip/16 dev $interface; fi
exit 0
EOS
chmod +x s.sh
bb zcip -q v0 ./s.sh; echo rc=$?; for i in $(seq 200); do grep -q config log.txt 2>/dev/null && break; sleep 0.1; done; cat log.txt
EOF_INNER
unshare -rn bash t_inner.sh
## zcip SIGTERM [timeout=60]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
unshare -n sleep 200 & PEER=$!
for i in $(seq 100); do [ "$(readlink /proc/$PEER/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v1 netns $PEER
ip link set v0 up
pe() { nsenter -t $PEER -n "$@"; }
pe ip link set lo up; pe ip link set v1 up
cat > s.sh <<'EOS'
#!/bin/sh
echo "script $1 $interface ${ip:-noip}" >> log.txt
[ -n "$ZFAIL" ] && [ "$1" = "$ZFAIL" ] && exit 3
if [ "$1" = config ] && [ -n "$ZCFG" ]; then ip addr add $ip/16 dev $interface; fi
exit 0
EOS
chmod +x s.sh
bb zcip -f v0 ./s.sh > out.txt 2>&1 & Z=$!; sleep 1; kill -TERM $Z; wait $Z; echo rc=$?; cat out.txt log.txt
EOF_INNER
unshare -rn bash t_inner.sh
## zcip unknown option [timeout=60]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
unshare -n sleep 200 & PEER=$!
for i in $(seq 100); do [ "$(readlink /proc/$PEER/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link set v1 netns $PEER
ip link set v0 up
pe() { nsenter -t $PEER -n "$@"; }
pe ip link set lo up; pe ip link set v1 up
cat > s.sh <<'EOS'
#!/bin/sh
echo "script $1 $interface ${ip:-noip}" >> log.txt
[ -n "$ZFAIL" ] && [ "$1" = "$ZFAIL" ] && exit 3
if [ "$1" = config ] && [ -n "$ZCFG" ]; then ip addr add $ip/16 dev $interface; fi
exit 0
EOS
chmod +x s.sh
bb zcip -z v0 ./s.sh 2>&1 | head -3; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
