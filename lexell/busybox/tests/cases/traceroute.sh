## traceroute no arguments
bb traceroute
## traceroute --help
bb traceroute --help
## traceroute6 --help
bb traceroute6 --help
## traceroute bad option
bb traceroute -X 127.0.0.1
## traceroute without privileges
bb traceroute -n 127.0.0.1
## traceroute6 without privileges
bb traceroute6 -n ::1
## traceroute localhost [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
nrm() { sed -E 's/[0-9]+\.[0-9]{3} ms/N ms/g'; }
bb traceroute 127.0.0.1 | nrm; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## traceroute -n localhost [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
nrm() { sed -E 's/[0-9]+\.[0-9]{3} ms/N ms/g'; }
bb traceroute -n 127.0.0.1 | nrm
EOF_INNER
unshare -rn bash t_inner.sh
## traceroute -I localhost [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
nrm() { sed -E 's/[0-9]+\.[0-9]{3} ms/N ms/g'; }
bb traceroute -I -n -q 1 127.0.0.1 | nrm
EOF_INNER
unshare -rn bash t_inner.sh
## traceroute -v localhost [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
nrm() { sed -E 's/[0-9]+\.[0-9]{3} ms/N ms/g'; }
bb traceroute -v -n -q 2 127.0.0.1 | nrm
EOF_INNER
unshare -rn bash t_inner.sh
## traceroute -vI sees its own echo requests [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
nrm() { sed -E 's/[0-9]+\.[0-9]{3} ms/N ms/g'; }
bb traceroute -v -I -n -q 1 127.0.0.1 | nrm | sed -E 's/^0000: 08 00 .. .. .. ../0000: 08 00 X X X X/'
EOF_INNER
unshare -rn bash t_inner.sh
## traceroute6 localhost [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
nrm() { sed -E 's/[0-9]+\.[0-9]{3} ms/N ms/g'; }
bb traceroute6 -n ::1 | nrm
EOF_INNER
unshare -rn bash t_inner.sh
## traceroute6 -I localhost [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
nrm() { sed -E 's/[0-9]+\.[0-9]{3} ms/N ms/g'; }
bb traceroute6 -I -n ::1 | nrm
EOF_INNER
unshare -rn bash t_inner.sh
## traceroute6 -v localhost [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
nrm() { sed -E 's/[0-9]+\.[0-9]{3} ms/N ms/g'; }
bb traceroute6 -v -n -q 1 ::1 | nrm
EOF_INNER
unshare -rn bash t_inner.sh
## traceroute -6 localhost [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
nrm() { sed -E 's/[0-9]+\.[0-9]{3} ms/N ms/g'; }
bb traceroute -6 -n localhost | nrm
EOF_INNER
unshare -rn bash t_inner.sh
## traceroute -4 localhost [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
nrm() { sed -E 's/[0-9]+\.[0-9]{3} ms/N ms/g'; }
bb traceroute -4 -n localhost | nrm
EOF_INNER
unshare -rn bash t_inner.sh
## traceroute6 IPv4 address [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
nrm() { sed -E 's/[0-9]+\.[0-9]{3} ms/N ms/g'; }
bb traceroute6 -n 127.0.0.1 | nrm; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## traceroute bad host [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
nrm() { sed -E 's/[0-9]+\.[0-9]{3} ms/N ms/g'; }
bb traceroute -n no.such.host.invalid; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## traceroute -m 0 [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
nrm() { sed -E 's/[0-9]+\.[0-9]{3} ms/N ms/g'; }
bb traceroute -m 0 127.0.0.1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## traceroute -m 256 [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
nrm() { sed -E 's/[0-9]+\.[0-9]{3} ms/N ms/g'; }
bb traceroute -m 256 127.0.0.1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## traceroute -f beyond -m [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
nrm() { sed -E 's/[0-9]+\.[0-9]{3} ms/N ms/g'; }
bb traceroute -m 5 -f 6 127.0.0.1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## traceroute -f 0 [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
nrm() { sed -E 's/[0-9]+\.[0-9]{3} ms/N ms/g'; }
bb traceroute -f 0 127.0.0.1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## traceroute -q 0 [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
nrm() { sed -E 's/[0-9]+\.[0-9]{3} ms/N ms/g'; }
bb traceroute -q 0 127.0.0.1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## traceroute -p bad [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
nrm() { sed -E 's/[0-9]+\.[0-9]{3} ms/N ms/g'; }
bb traceroute -p 65536 127.0.0.1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## traceroute -w 0 [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
nrm() { sed -E 's/[0-9]+\.[0-9]{3} ms/N ms/g'; }
bb traceroute -w 0 127.0.0.1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## traceroute -z too big [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
nrm() { sed -E 's/[0-9]+\.[0-9]{3} ms/N ms/g'; }
bb traceroute -z 3600001 127.0.0.1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## traceroute -t 256 [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
nrm() { sed -E 's/[0-9]+\.[0-9]{3} ms/N ms/g'; }
bb traceroute -t 256 127.0.0.1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## traceroute -t 16 [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
nrm() { sed -E 's/[0-9]+\.[0-9]{3} ms/N ms/g'; }
bb traceroute -n -t 16 -q 1 127.0.0.1 | nrm
EOF_INNER
unshare -rn bash t_inner.sh
## traceroute -F -r [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
nrm() { sed -E 's/[0-9]+\.[0-9]{3} ms/N ms/g'; }
bb traceroute -n -F -r -q 1 127.0.0.1 | nrm
EOF_INNER
unshare -rn bash t_inner.sh
## traceroute packet size [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
nrm() { sed -E 's/[0-9]+\.[0-9]{3} ms/N ms/g'; }
bb traceroute -n -q 1 127.0.0.1 100 | nrm
EOF_INNER
unshare -rn bash t_inner.sh
## traceroute packet size too small [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
nrm() { sed -E 's/[0-9]+\.[0-9]{3} ms/N ms/g'; }
bb traceroute -n 127.0.0.1 45; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## traceroute packet size too big [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
nrm() { sed -E 's/[0-9]+\.[0-9]{3} ms/N ms/g'; }
bb traceroute -n 127.0.0.1 32769; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## traceroute6 packet size [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
nrm() { sed -E 's/[0-9]+\.[0-9]{3} ms/N ms/g'; }
bb traceroute6 -n -q 1 ::1 1000 | nrm
EOF_INNER
unshare -rn bash t_inner.sh
## traceroute -I packet size [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
nrm() { sed -E 's/[0-9]+\.[0-9]{3} ms/N ms/g'; }
bb traceroute -I -n -q 1 127.0.0.1 1500 | nrm
EOF_INNER
unshare -rn bash t_inner.sh
## traceroute -l [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
nrm() { sed -E 's/[0-9]+\.[0-9]{3} ms/N ms/g'; }
bb traceroute -l -n -q 1 127.0.0.1 | nrm
EOF_INNER
unshare -rn bash t_inner.sh
## traceroute -s [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
nrm() { sed -E 's/[0-9]+\.[0-9]{3} ms/N ms/g'; }
bb traceroute -n -q 1 -s 127.0.0.1 127.0.0.1 | nrm
EOF_INNER
unshare -rn bash t_inner.sh
## traceroute -s unknown address [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
nrm() { sed -E 's/[0-9]+\.[0-9]{3} ms/N ms/g'; }
bb traceroute -n -q 1 -s 10.9.9.9 127.0.0.1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## traceroute -s bad address [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
nrm() { sed -E 's/[0-9]+\.[0-9]{3} ms/N ms/g'; }
bb traceroute -n -q 1 -s nonsense.invalid 127.0.0.1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## traceroute -i lo [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
nrm() { sed -E 's/[0-9]+\.[0-9]{3} ms/N ms/g'; }
bb traceroute -n -q 1 -i lo 127.0.0.1 | nrm
EOF_INNER
unshare -rn bash t_inner.sh
## traceroute -i bad interface [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
nrm() { sed -E 's/[0-9]+\.[0-9]{3} ms/N ms/g'; }
bb traceroute -n -q 1 -i nosuch0 127.0.0.1 2>&1 | nrm
EOF_INNER
unshare -rn bash t_inner.sh
## traceroute -z pause [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
nrm() { sed -E 's/[0-9]+\.[0-9]{3} ms/N ms/g'; }
bb traceroute -n -q 2 -z 50 127.0.0.1 | nrm
EOF_INNER
unshare -rn bash t_inner.sh
## traceroute -p port [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
nrm() { sed -E 's/[0-9]+\.[0-9]{3} ms/N ms/g'; }
bb traceroute -n -q 1 -p 40000 127.0.0.1 | nrm
EOF_INNER
unshare -rn bash t_inner.sh
## traceroute -d is accepted [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
nrm() { sed -E 's/[0-9]+\.[0-9]{3} ms/N ms/g'; }
bb traceroute -n -d -q 1 127.0.0.1 | nrm
EOF_INNER
unshare -rn bash t_inner.sh
## traceroute host:port [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
nrm() { sed -E 's/[0-9]+\.[0-9]{3} ms/N ms/g'; }
bb traceroute -n -q 1 127.0.0.1:99 | nrm
EOF_INNER
unshare -rn bash t_inner.sh
## traceroute6 [::1] [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
nrm() { sed -E 's/[0-9]+\.[0-9]{3} ms/N ms/g'; }
bb traceroute6 -n -q 1 '[::1]' | nrm
EOF_INNER
unshare -rn bash t_inner.sh
## traceroute two hops [timeout=40]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
unshare -n sleep 200 & RT=$!
unshare -n sleep 200 & TG=$!
for i in $(seq 100); do [ "$(readlink /proc/$TG/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && [ "$(readlink /proc/$RT/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
rt() { nsenter -t $RT -n "$@"; }
tg() { nsenter -t $TG -n "$@"; }
ip link add v0 address 02:00:00:00:00:01 type veth peer name r0 address 02:00:00:00:00:02
ip link set r0 netns $RT
ip link add t0 address 02:00:00:00:00:04 type veth peer name r1 address 02:00:00:00:00:03
ip link set t0 netns $TG
ip link set r1 netns $RT
ip link set v0 up; ip addr add 10.1.0.1/24 dev v0; ip route add default via 10.1.0.2
ip -6 addr add fd01::1/64 dev v0 nodad; ip -6 route add default via fd01::2
rt ip link set lo up; rt ip link set r0 up; rt ip link set r1 up
rt ip addr add 10.1.0.2/24 dev r0; rt ip addr add 10.2.0.1/24 dev r1
rt ip -6 addr add fd01::2/64 dev r0 nodad; rt ip route add unreachable 10.4.0.0/24; rt ip route add prohibit 10.5.0.0/24; rt ip route add blackhole 10.6.0.0/24; rt ip -6 route add unreachable fd04::/64; rt ip -6 route add prohibit fd05::/64; rt ip -6 route add blackhole fd06::/64; rt ip -6 addr add fd02::1/64 dev r1 nodad
rt sh -c 'echo 1 > /proc/sys/net/ipv4/ip_forward; echo 1 > /proc/sys/net/ipv6/conf/all/forwarding; echo 0 > /proc/sys/net/ipv4/icmp_ratelimit; echo 0 > /proc/sys/net/ipv6/icmp/ratelimit'
tg ip link set lo up; tg ip link set t0 up; tg ip addr add 10.2.0.2/24 dev t0; tg ip route add default via 10.2.0.1
tg ip -6 addr add fd02::2/64 dev t0 nodad; tg ip -6 route add default via fd02::1
tg sh -c 'echo 0 > /proc/sys/net/ipv4/icmp_ratelimit; echo 0 > /proc/sys/net/ipv6/icmp/ratelimit'
nrm() { sed -E 's/[0-9]+\.[0-9]{3} ms/N ms/g'; }
bb traceroute -n 10.2.0.2 | nrm
EOF_INNER
unshare -rn bash t_inner.sh
## traceroute two hops with names [timeout=40]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
unshare -n sleep 200 & RT=$!
unshare -n sleep 200 & TG=$!
for i in $(seq 100); do [ "$(readlink /proc/$TG/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && [ "$(readlink /proc/$RT/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
rt() { nsenter -t $RT -n "$@"; }
tg() { nsenter -t $TG -n "$@"; }
ip link add v0 address 02:00:00:00:00:01 type veth peer name r0 address 02:00:00:00:00:02
ip link set r0 netns $RT
ip link add t0 address 02:00:00:00:00:04 type veth peer name r1 address 02:00:00:00:00:03
ip link set t0 netns $TG
ip link set r1 netns $RT
ip link set v0 up; ip addr add 10.1.0.1/24 dev v0; ip route add default via 10.1.0.2
ip -6 addr add fd01::1/64 dev v0 nodad; ip -6 route add default via fd01::2
rt ip link set lo up; rt ip link set r0 up; rt ip link set r1 up
rt ip addr add 10.1.0.2/24 dev r0; rt ip addr add 10.2.0.1/24 dev r1
rt ip -6 addr add fd01::2/64 dev r0 nodad; rt ip route add unreachable 10.4.0.0/24; rt ip route add prohibit 10.5.0.0/24; rt ip route add blackhole 10.6.0.0/24; rt ip -6 route add unreachable fd04::/64; rt ip -6 route add prohibit fd05::/64; rt ip -6 route add blackhole fd06::/64; rt ip -6 addr add fd02::1/64 dev r1 nodad
rt sh -c 'echo 1 > /proc/sys/net/ipv4/ip_forward; echo 1 > /proc/sys/net/ipv6/conf/all/forwarding; echo 0 > /proc/sys/net/ipv4/icmp_ratelimit; echo 0 > /proc/sys/net/ipv6/icmp/ratelimit'
tg ip link set lo up; tg ip link set t0 up; tg ip addr add 10.2.0.2/24 dev t0; tg ip route add default via 10.2.0.1
tg ip -6 addr add fd02::2/64 dev t0 nodad; tg ip -6 route add default via fd02::1
tg sh -c 'echo 0 > /proc/sys/net/ipv4/icmp_ratelimit; echo 0 > /proc/sys/net/ipv6/icmp/ratelimit'
nrm() { sed -E 's/[0-9]+\.[0-9]{3} ms/N ms/g'; }
bb traceroute 10.2.0.2 | nrm
EOF_INNER
unshare -rn bash t_inner.sh
## traceroute -I two hops [timeout=40]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
unshare -n sleep 200 & RT=$!
unshare -n sleep 200 & TG=$!
for i in $(seq 100); do [ "$(readlink /proc/$TG/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && [ "$(readlink /proc/$RT/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
rt() { nsenter -t $RT -n "$@"; }
tg() { nsenter -t $TG -n "$@"; }
ip link add v0 address 02:00:00:00:00:01 type veth peer name r0 address 02:00:00:00:00:02
ip link set r0 netns $RT
ip link add t0 address 02:00:00:00:00:04 type veth peer name r1 address 02:00:00:00:00:03
ip link set t0 netns $TG
ip link set r1 netns $RT
ip link set v0 up; ip addr add 10.1.0.1/24 dev v0; ip route add default via 10.1.0.2
ip -6 addr add fd01::1/64 dev v0 nodad; ip -6 route add default via fd01::2
rt ip link set lo up; rt ip link set r0 up; rt ip link set r1 up
rt ip addr add 10.1.0.2/24 dev r0; rt ip addr add 10.2.0.1/24 dev r1
rt ip -6 addr add fd01::2/64 dev r0 nodad; rt ip route add unreachable 10.4.0.0/24; rt ip route add prohibit 10.5.0.0/24; rt ip route add blackhole 10.6.0.0/24; rt ip -6 route add unreachable fd04::/64; rt ip -6 route add prohibit fd05::/64; rt ip -6 route add blackhole fd06::/64; rt ip -6 addr add fd02::1/64 dev r1 nodad
rt sh -c 'echo 1 > /proc/sys/net/ipv4/ip_forward; echo 1 > /proc/sys/net/ipv6/conf/all/forwarding; echo 0 > /proc/sys/net/ipv4/icmp_ratelimit; echo 0 > /proc/sys/net/ipv6/icmp/ratelimit'
tg ip link set lo up; tg ip link set t0 up; tg ip addr add 10.2.0.2/24 dev t0; tg ip route add default via 10.2.0.1
tg ip -6 addr add fd02::2/64 dev t0 nodad; tg ip -6 route add default via fd02::1
tg sh -c 'echo 0 > /proc/sys/net/ipv4/icmp_ratelimit; echo 0 > /proc/sys/net/ipv6/icmp/ratelimit'
nrm() { sed -E 's/[0-9]+\.[0-9]{3} ms/N ms/g'; }
bb traceroute -I -n 10.2.0.2 | nrm
EOF_INNER
unshare -rn bash t_inner.sh
## traceroute -v two hops [timeout=40]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
unshare -n sleep 200 & RT=$!
unshare -n sleep 200 & TG=$!
for i in $(seq 100); do [ "$(readlink /proc/$TG/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && [ "$(readlink /proc/$RT/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
rt() { nsenter -t $RT -n "$@"; }
tg() { nsenter -t $TG -n "$@"; }
ip link add v0 address 02:00:00:00:00:01 type veth peer name r0 address 02:00:00:00:00:02
ip link set r0 netns $RT
ip link add t0 address 02:00:00:00:00:04 type veth peer name r1 address 02:00:00:00:00:03
ip link set t0 netns $TG
ip link set r1 netns $RT
ip link set v0 up; ip addr add 10.1.0.1/24 dev v0; ip route add default via 10.1.0.2
ip -6 addr add fd01::1/64 dev v0 nodad; ip -6 route add default via fd01::2
rt ip link set lo up; rt ip link set r0 up; rt ip link set r1 up
rt ip addr add 10.1.0.2/24 dev r0; rt ip addr add 10.2.0.1/24 dev r1
rt ip -6 addr add fd01::2/64 dev r0 nodad; rt ip route add unreachable 10.4.0.0/24; rt ip route add prohibit 10.5.0.0/24; rt ip route add blackhole 10.6.0.0/24; rt ip -6 route add unreachable fd04::/64; rt ip -6 route add prohibit fd05::/64; rt ip -6 route add blackhole fd06::/64; rt ip -6 addr add fd02::1/64 dev r1 nodad
rt sh -c 'echo 1 > /proc/sys/net/ipv4/ip_forward; echo 1 > /proc/sys/net/ipv6/conf/all/forwarding; echo 0 > /proc/sys/net/ipv4/icmp_ratelimit; echo 0 > /proc/sys/net/ipv6/icmp/ratelimit'
tg ip link set lo up; tg ip link set t0 up; tg ip addr add 10.2.0.2/24 dev t0; tg ip route add default via 10.2.0.1
tg ip -6 addr add fd02::2/64 dev t0 nodad; tg ip -6 route add default via fd02::1
tg sh -c 'echo 0 > /proc/sys/net/ipv4/icmp_ratelimit; echo 0 > /proc/sys/net/ipv6/icmp/ratelimit'
nrm() { sed -E 's/[0-9]+\.[0-9]{3} ms/N ms/g'; }
bb traceroute -v -n 10.2.0.2 | nrm
EOF_INNER
unshare -rn bash t_inner.sh
## traceroute -l two hops [timeout=40]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
unshare -n sleep 200 & RT=$!
unshare -n sleep 200 & TG=$!
for i in $(seq 100); do [ "$(readlink /proc/$TG/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && [ "$(readlink /proc/$RT/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
rt() { nsenter -t $RT -n "$@"; }
tg() { nsenter -t $TG -n "$@"; }
ip link add v0 address 02:00:00:00:00:01 type veth peer name r0 address 02:00:00:00:00:02
ip link set r0 netns $RT
ip link add t0 address 02:00:00:00:00:04 type veth peer name r1 address 02:00:00:00:00:03
ip link set t0 netns $TG
ip link set r1 netns $RT
ip link set v0 up; ip addr add 10.1.0.1/24 dev v0; ip route add default via 10.1.0.2
ip -6 addr add fd01::1/64 dev v0 nodad; ip -6 route add default via fd01::2
rt ip link set lo up; rt ip link set r0 up; rt ip link set r1 up
rt ip addr add 10.1.0.2/24 dev r0; rt ip addr add 10.2.0.1/24 dev r1
rt ip -6 addr add fd01::2/64 dev r0 nodad; rt ip route add unreachable 10.4.0.0/24; rt ip route add prohibit 10.5.0.0/24; rt ip route add blackhole 10.6.0.0/24; rt ip -6 route add unreachable fd04::/64; rt ip -6 route add prohibit fd05::/64; rt ip -6 route add blackhole fd06::/64; rt ip -6 addr add fd02::1/64 dev r1 nodad
rt sh -c 'echo 1 > /proc/sys/net/ipv4/ip_forward; echo 1 > /proc/sys/net/ipv6/conf/all/forwarding; echo 0 > /proc/sys/net/ipv4/icmp_ratelimit; echo 0 > /proc/sys/net/ipv6/icmp/ratelimit'
tg ip link set lo up; tg ip link set t0 up; tg ip addr add 10.2.0.2/24 dev t0; tg ip route add default via 10.2.0.1
tg ip -6 addr add fd02::2/64 dev t0 nodad; tg ip -6 route add default via fd02::1
tg sh -c 'echo 0 > /proc/sys/net/ipv4/icmp_ratelimit; echo 0 > /proc/sys/net/ipv6/icmp/ratelimit'
nrm() { sed -E 's/[0-9]+\.[0-9]{3} ms/N ms/g'; }
bb traceroute -l -n 10.2.0.2 | nrm
EOF_INNER
unshare -rn bash t_inner.sh
## traceroute -f 2 [timeout=40]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
unshare -n sleep 200 & RT=$!
unshare -n sleep 200 & TG=$!
for i in $(seq 100); do [ "$(readlink /proc/$TG/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && [ "$(readlink /proc/$RT/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
rt() { nsenter -t $RT -n "$@"; }
tg() { nsenter -t $TG -n "$@"; }
ip link add v0 address 02:00:00:00:00:01 type veth peer name r0 address 02:00:00:00:00:02
ip link set r0 netns $RT
ip link add t0 address 02:00:00:00:00:04 type veth peer name r1 address 02:00:00:00:00:03
ip link set t0 netns $TG
ip link set r1 netns $RT
ip link set v0 up; ip addr add 10.1.0.1/24 dev v0; ip route add default via 10.1.0.2
ip -6 addr add fd01::1/64 dev v0 nodad; ip -6 route add default via fd01::2
rt ip link set lo up; rt ip link set r0 up; rt ip link set r1 up
rt ip addr add 10.1.0.2/24 dev r0; rt ip addr add 10.2.0.1/24 dev r1
rt ip -6 addr add fd01::2/64 dev r0 nodad; rt ip route add unreachable 10.4.0.0/24; rt ip route add prohibit 10.5.0.0/24; rt ip route add blackhole 10.6.0.0/24; rt ip -6 route add unreachable fd04::/64; rt ip -6 route add prohibit fd05::/64; rt ip -6 route add blackhole fd06::/64; rt ip -6 addr add fd02::1/64 dev r1 nodad
rt sh -c 'echo 1 > /proc/sys/net/ipv4/ip_forward; echo 1 > /proc/sys/net/ipv6/conf/all/forwarding; echo 0 > /proc/sys/net/ipv4/icmp_ratelimit; echo 0 > /proc/sys/net/ipv6/icmp/ratelimit'
tg ip link set lo up; tg ip link set t0 up; tg ip addr add 10.2.0.2/24 dev t0; tg ip route add default via 10.2.0.1
tg ip -6 addr add fd02::2/64 dev t0 nodad; tg ip -6 route add default via fd02::1
tg sh -c 'echo 0 > /proc/sys/net/ipv4/icmp_ratelimit; echo 0 > /proc/sys/net/ipv6/icmp/ratelimit'
nrm() { sed -E 's/[0-9]+\.[0-9]{3} ms/N ms/g'; }
bb traceroute -n -f 2 10.2.0.2 | nrm
EOF_INNER
unshare -rn bash t_inner.sh
## traceroute -m 1 [timeout=40]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
unshare -n sleep 200 & RT=$!
unshare -n sleep 200 & TG=$!
for i in $(seq 100); do [ "$(readlink /proc/$TG/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && [ "$(readlink /proc/$RT/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
rt() { nsenter -t $RT -n "$@"; }
tg() { nsenter -t $TG -n "$@"; }
ip link add v0 address 02:00:00:00:00:01 type veth peer name r0 address 02:00:00:00:00:02
ip link set r0 netns $RT
ip link add t0 address 02:00:00:00:00:04 type veth peer name r1 address 02:00:00:00:00:03
ip link set t0 netns $TG
ip link set r1 netns $RT
ip link set v0 up; ip addr add 10.1.0.1/24 dev v0; ip route add default via 10.1.0.2
ip -6 addr add fd01::1/64 dev v0 nodad; ip -6 route add default via fd01::2
rt ip link set lo up; rt ip link set r0 up; rt ip link set r1 up
rt ip addr add 10.1.0.2/24 dev r0; rt ip addr add 10.2.0.1/24 dev r1
rt ip -6 addr add fd01::2/64 dev r0 nodad; rt ip route add unreachable 10.4.0.0/24; rt ip route add prohibit 10.5.0.0/24; rt ip route add blackhole 10.6.0.0/24; rt ip -6 route add unreachable fd04::/64; rt ip -6 route add prohibit fd05::/64; rt ip -6 route add blackhole fd06::/64; rt ip -6 addr add fd02::1/64 dev r1 nodad
rt sh -c 'echo 1 > /proc/sys/net/ipv4/ip_forward; echo 1 > /proc/sys/net/ipv6/conf/all/forwarding; echo 0 > /proc/sys/net/ipv4/icmp_ratelimit; echo 0 > /proc/sys/net/ipv6/icmp/ratelimit'
tg ip link set lo up; tg ip link set t0 up; tg ip addr add 10.2.0.2/24 dev t0; tg ip route add default via 10.2.0.1
tg ip -6 addr add fd02::2/64 dev t0 nodad; tg ip -6 route add default via fd02::1
tg sh -c 'echo 0 > /proc/sys/net/ipv4/icmp_ratelimit; echo 0 > /proc/sys/net/ipv6/icmp/ratelimit'
nrm() { sed -E 's/[0-9]+\.[0-9]{3} ms/N ms/g'; }
bb traceroute -n -m 1 10.2.0.2 | nrm
EOF_INNER
unshare -rn bash t_inner.sh
## traceroute6 two hops [timeout=40]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
unshare -n sleep 200 & RT=$!
unshare -n sleep 200 & TG=$!
for i in $(seq 100); do [ "$(readlink /proc/$TG/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && [ "$(readlink /proc/$RT/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
rt() { nsenter -t $RT -n "$@"; }
tg() { nsenter -t $TG -n "$@"; }
ip link add v0 address 02:00:00:00:00:01 type veth peer name r0 address 02:00:00:00:00:02
ip link set r0 netns $RT
ip link add t0 address 02:00:00:00:00:04 type veth peer name r1 address 02:00:00:00:00:03
ip link set t0 netns $TG
ip link set r1 netns $RT
ip link set v0 up; ip addr add 10.1.0.1/24 dev v0; ip route add default via 10.1.0.2
ip -6 addr add fd01::1/64 dev v0 nodad; ip -6 route add default via fd01::2
rt ip link set lo up; rt ip link set r0 up; rt ip link set r1 up
rt ip addr add 10.1.0.2/24 dev r0; rt ip addr add 10.2.0.1/24 dev r1
rt ip -6 addr add fd01::2/64 dev r0 nodad; rt ip route add unreachable 10.4.0.0/24; rt ip route add prohibit 10.5.0.0/24; rt ip route add blackhole 10.6.0.0/24; rt ip -6 route add unreachable fd04::/64; rt ip -6 route add prohibit fd05::/64; rt ip -6 route add blackhole fd06::/64; rt ip -6 addr add fd02::1/64 dev r1 nodad
rt sh -c 'echo 1 > /proc/sys/net/ipv4/ip_forward; echo 1 > /proc/sys/net/ipv6/conf/all/forwarding; echo 0 > /proc/sys/net/ipv4/icmp_ratelimit; echo 0 > /proc/sys/net/ipv6/icmp/ratelimit'
tg ip link set lo up; tg ip link set t0 up; tg ip addr add 10.2.0.2/24 dev t0; tg ip route add default via 10.2.0.1
tg ip -6 addr add fd02::2/64 dev t0 nodad; tg ip -6 route add default via fd02::1
tg sh -c 'echo 0 > /proc/sys/net/ipv4/icmp_ratelimit; echo 0 > /proc/sys/net/ipv6/icmp/ratelimit'
nrm() { sed -E 's/[0-9]+\.[0-9]{3} ms/N ms/g'; }
bb traceroute6 -n fd02::2 | nrm
EOF_INNER
unshare -rn bash t_inner.sh
## traceroute6 -I two hops [timeout=40]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
unshare -n sleep 200 & RT=$!
unshare -n sleep 200 & TG=$!
for i in $(seq 100); do [ "$(readlink /proc/$TG/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && [ "$(readlink /proc/$RT/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
rt() { nsenter -t $RT -n "$@"; }
tg() { nsenter -t $TG -n "$@"; }
ip link add v0 address 02:00:00:00:00:01 type veth peer name r0 address 02:00:00:00:00:02
ip link set r0 netns $RT
ip link add t0 address 02:00:00:00:00:04 type veth peer name r1 address 02:00:00:00:00:03
ip link set t0 netns $TG
ip link set r1 netns $RT
ip link set v0 up; ip addr add 10.1.0.1/24 dev v0; ip route add default via 10.1.0.2
ip -6 addr add fd01::1/64 dev v0 nodad; ip -6 route add default via fd01::2
rt ip link set lo up; rt ip link set r0 up; rt ip link set r1 up
rt ip addr add 10.1.0.2/24 dev r0; rt ip addr add 10.2.0.1/24 dev r1
rt ip -6 addr add fd01::2/64 dev r0 nodad; rt ip route add unreachable 10.4.0.0/24; rt ip route add prohibit 10.5.0.0/24; rt ip route add blackhole 10.6.0.0/24; rt ip -6 route add unreachable fd04::/64; rt ip -6 route add prohibit fd05::/64; rt ip -6 route add blackhole fd06::/64; rt ip -6 addr add fd02::1/64 dev r1 nodad
rt sh -c 'echo 1 > /proc/sys/net/ipv4/ip_forward; echo 1 > /proc/sys/net/ipv6/conf/all/forwarding; echo 0 > /proc/sys/net/ipv4/icmp_ratelimit; echo 0 > /proc/sys/net/ipv6/icmp/ratelimit'
tg ip link set lo up; tg ip link set t0 up; tg ip addr add 10.2.0.2/24 dev t0; tg ip route add default via 10.2.0.1
tg ip -6 addr add fd02::2/64 dev t0 nodad; tg ip -6 route add default via fd02::1
tg sh -c 'echo 0 > /proc/sys/net/ipv4/icmp_ratelimit; echo 0 > /proc/sys/net/ipv6/icmp/ratelimit'
nrm() { sed -E 's/[0-9]+\.[0-9]{3} ms/N ms/g'; }
bb traceroute6 -I -n fd02::2 | nrm
EOF_INNER
unshare -rn bash t_inner.sh
## traceroute6 -v two hops [timeout=40]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
unshare -n sleep 200 & RT=$!
unshare -n sleep 200 & TG=$!
for i in $(seq 100); do [ "$(readlink /proc/$TG/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && [ "$(readlink /proc/$RT/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
rt() { nsenter -t $RT -n "$@"; }
tg() { nsenter -t $TG -n "$@"; }
ip link add v0 address 02:00:00:00:00:01 type veth peer name r0 address 02:00:00:00:00:02
ip link set r0 netns $RT
ip link add t0 address 02:00:00:00:00:04 type veth peer name r1 address 02:00:00:00:00:03
ip link set t0 netns $TG
ip link set r1 netns $RT
ip link set v0 up; ip addr add 10.1.0.1/24 dev v0; ip route add default via 10.1.0.2
ip -6 addr add fd01::1/64 dev v0 nodad; ip -6 route add default via fd01::2
rt ip link set lo up; rt ip link set r0 up; rt ip link set r1 up
rt ip addr add 10.1.0.2/24 dev r0; rt ip addr add 10.2.0.1/24 dev r1
rt ip -6 addr add fd01::2/64 dev r0 nodad; rt ip route add unreachable 10.4.0.0/24; rt ip route add prohibit 10.5.0.0/24; rt ip route add blackhole 10.6.0.0/24; rt ip -6 route add unreachable fd04::/64; rt ip -6 route add prohibit fd05::/64; rt ip -6 route add blackhole fd06::/64; rt ip -6 addr add fd02::1/64 dev r1 nodad
rt sh -c 'echo 1 > /proc/sys/net/ipv4/ip_forward; echo 1 > /proc/sys/net/ipv6/conf/all/forwarding; echo 0 > /proc/sys/net/ipv4/icmp_ratelimit; echo 0 > /proc/sys/net/ipv6/icmp/ratelimit'
tg ip link set lo up; tg ip link set t0 up; tg ip addr add 10.2.0.2/24 dev t0; tg ip route add default via 10.2.0.1
tg ip -6 addr add fd02::2/64 dev t0 nodad; tg ip -6 route add default via fd02::1
tg sh -c 'echo 0 > /proc/sys/net/ipv4/icmp_ratelimit; echo 0 > /proc/sys/net/ipv6/icmp/ratelimit'
nrm() { sed -E 's/[0-9]+\.[0-9]{3} ms/N ms/g'; }
bb traceroute6 -v -n -q 1 fd02::2 | nrm
EOF_INNER
unshare -rn bash t_inner.sh
## traceroute host unreachable [timeout=40]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
unshare -n sleep 200 & RT=$!
unshare -n sleep 200 & TG=$!
for i in $(seq 100); do [ "$(readlink /proc/$TG/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && [ "$(readlink /proc/$RT/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
rt() { nsenter -t $RT -n "$@"; }
tg() { nsenter -t $TG -n "$@"; }
ip link add v0 address 02:00:00:00:00:01 type veth peer name r0 address 02:00:00:00:00:02
ip link set r0 netns $RT
ip link add t0 address 02:00:00:00:00:04 type veth peer name r1 address 02:00:00:00:00:03
ip link set t0 netns $TG
ip link set r1 netns $RT
ip link set v0 up; ip addr add 10.1.0.1/24 dev v0; ip route add default via 10.1.0.2
ip -6 addr add fd01::1/64 dev v0 nodad; ip -6 route add default via fd01::2
rt ip link set lo up; rt ip link set r0 up; rt ip link set r1 up
rt ip addr add 10.1.0.2/24 dev r0; rt ip addr add 10.2.0.1/24 dev r1
rt ip -6 addr add fd01::2/64 dev r0 nodad; rt ip route add unreachable 10.4.0.0/24; rt ip route add prohibit 10.5.0.0/24; rt ip route add blackhole 10.6.0.0/24; rt ip -6 route add unreachable fd04::/64; rt ip -6 route add prohibit fd05::/64; rt ip -6 route add blackhole fd06::/64; rt ip -6 addr add fd02::1/64 dev r1 nodad
rt sh -c 'echo 1 > /proc/sys/net/ipv4/ip_forward; echo 1 > /proc/sys/net/ipv6/conf/all/forwarding; echo 0 > /proc/sys/net/ipv4/icmp_ratelimit; echo 0 > /proc/sys/net/ipv6/icmp/ratelimit'
tg ip link set lo up; tg ip link set t0 up; tg ip addr add 10.2.0.2/24 dev t0; tg ip route add default via 10.2.0.1
tg ip -6 addr add fd02::2/64 dev t0 nodad; tg ip -6 route add default via fd02::1
tg sh -c 'echo 0 > /proc/sys/net/ipv4/icmp_ratelimit; echo 0 > /proc/sys/net/ipv6/icmp/ratelimit'
nrm() { sed -E 's/[0-9]+\.[0-9]{3} ms/N ms/g'; }
bb traceroute -n 10.4.0.9 | nrm
EOF_INNER
unshare -rn bash t_inner.sh
## traceroute admin prohibited [timeout=40]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
unshare -n sleep 200 & RT=$!
unshare -n sleep 200 & TG=$!
for i in $(seq 100); do [ "$(readlink /proc/$TG/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && [ "$(readlink /proc/$RT/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
rt() { nsenter -t $RT -n "$@"; }
tg() { nsenter -t $TG -n "$@"; }
ip link add v0 address 02:00:00:00:00:01 type veth peer name r0 address 02:00:00:00:00:02
ip link set r0 netns $RT
ip link add t0 address 02:00:00:00:00:04 type veth peer name r1 address 02:00:00:00:00:03
ip link set t0 netns $TG
ip link set r1 netns $RT
ip link set v0 up; ip addr add 10.1.0.1/24 dev v0; ip route add default via 10.1.0.2
ip -6 addr add fd01::1/64 dev v0 nodad; ip -6 route add default via fd01::2
rt ip link set lo up; rt ip link set r0 up; rt ip link set r1 up
rt ip addr add 10.1.0.2/24 dev r0; rt ip addr add 10.2.0.1/24 dev r1
rt ip -6 addr add fd01::2/64 dev r0 nodad; rt ip route add unreachable 10.4.0.0/24; rt ip route add prohibit 10.5.0.0/24; rt ip route add blackhole 10.6.0.0/24; rt ip -6 route add unreachable fd04::/64; rt ip -6 route add prohibit fd05::/64; rt ip -6 route add blackhole fd06::/64; rt ip -6 addr add fd02::1/64 dev r1 nodad
rt sh -c 'echo 1 > /proc/sys/net/ipv4/ip_forward; echo 1 > /proc/sys/net/ipv6/conf/all/forwarding; echo 0 > /proc/sys/net/ipv4/icmp_ratelimit; echo 0 > /proc/sys/net/ipv6/icmp/ratelimit'
tg ip link set lo up; tg ip link set t0 up; tg ip addr add 10.2.0.2/24 dev t0; tg ip route add default via 10.2.0.1
tg ip -6 addr add fd02::2/64 dev t0 nodad; tg ip -6 route add default via fd02::1
tg sh -c 'echo 0 > /proc/sys/net/ipv4/icmp_ratelimit; echo 0 > /proc/sys/net/ipv6/icmp/ratelimit'
nrm() { sed -E 's/[0-9]+\.[0-9]{3} ms/N ms/g'; }
bb traceroute -n 10.5.0.9 | nrm
EOF_INNER
unshare -rn bash t_inner.sh
## traceroute net unreachable [timeout=40]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
unshare -n sleep 200 & RT=$!
unshare -n sleep 200 & TG=$!
for i in $(seq 100); do [ "$(readlink /proc/$TG/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && [ "$(readlink /proc/$RT/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
rt() { nsenter -t $RT -n "$@"; }
tg() { nsenter -t $TG -n "$@"; }
ip link add v0 address 02:00:00:00:00:01 type veth peer name r0 address 02:00:00:00:00:02
ip link set r0 netns $RT
ip link add t0 address 02:00:00:00:00:04 type veth peer name r1 address 02:00:00:00:00:03
ip link set t0 netns $TG
ip link set r1 netns $RT
ip link set v0 up; ip addr add 10.1.0.1/24 dev v0; ip route add default via 10.1.0.2
ip -6 addr add fd01::1/64 dev v0 nodad; ip -6 route add default via fd01::2
rt ip link set lo up; rt ip link set r0 up; rt ip link set r1 up
rt ip addr add 10.1.0.2/24 dev r0; rt ip addr add 10.2.0.1/24 dev r1
rt ip -6 addr add fd01::2/64 dev r0 nodad; rt ip route add unreachable 10.4.0.0/24; rt ip route add prohibit 10.5.0.0/24; rt ip route add blackhole 10.6.0.0/24; rt ip -6 route add unreachable fd04::/64; rt ip -6 route add prohibit fd05::/64; rt ip -6 route add blackhole fd06::/64; rt ip -6 addr add fd02::1/64 dev r1 nodad
rt sh -c 'echo 1 > /proc/sys/net/ipv4/ip_forward; echo 1 > /proc/sys/net/ipv6/conf/all/forwarding; echo 0 > /proc/sys/net/ipv4/icmp_ratelimit; echo 0 > /proc/sys/net/ipv6/icmp/ratelimit'
tg ip link set lo up; tg ip link set t0 up; tg ip addr add 10.2.0.2/24 dev t0; tg ip route add default via 10.2.0.1
tg ip -6 addr add fd02::2/64 dev t0 nodad; tg ip -6 route add default via fd02::1
tg sh -c 'echo 0 > /proc/sys/net/ipv4/icmp_ratelimit; echo 0 > /proc/sys/net/ipv6/icmp/ratelimit'
nrm() { sed -E 's/[0-9]+\.[0-9]{3} ms/N ms/g'; }
bb traceroute -n 10.7.0.9 | nrm
EOF_INNER
unshare -rn bash t_inner.sh
## traceroute -I net unreachable [timeout=40]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
unshare -n sleep 200 & RT=$!
unshare -n sleep 200 & TG=$!
for i in $(seq 100); do [ "$(readlink /proc/$TG/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && [ "$(readlink /proc/$RT/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
rt() { nsenter -t $RT -n "$@"; }
tg() { nsenter -t $TG -n "$@"; }
ip link add v0 address 02:00:00:00:00:01 type veth peer name r0 address 02:00:00:00:00:02
ip link set r0 netns $RT
ip link add t0 address 02:00:00:00:00:04 type veth peer name r1 address 02:00:00:00:00:03
ip link set t0 netns $TG
ip link set r1 netns $RT
ip link set v0 up; ip addr add 10.1.0.1/24 dev v0; ip route add default via 10.1.0.2
ip -6 addr add fd01::1/64 dev v0 nodad; ip -6 route add default via fd01::2
rt ip link set lo up; rt ip link set r0 up; rt ip link set r1 up
rt ip addr add 10.1.0.2/24 dev r0; rt ip addr add 10.2.0.1/24 dev r1
rt ip -6 addr add fd01::2/64 dev r0 nodad; rt ip route add unreachable 10.4.0.0/24; rt ip route add prohibit 10.5.0.0/24; rt ip route add blackhole 10.6.0.0/24; rt ip -6 route add unreachable fd04::/64; rt ip -6 route add prohibit fd05::/64; rt ip -6 route add blackhole fd06::/64; rt ip -6 addr add fd02::1/64 dev r1 nodad
rt sh -c 'echo 1 > /proc/sys/net/ipv4/ip_forward; echo 1 > /proc/sys/net/ipv6/conf/all/forwarding; echo 0 > /proc/sys/net/ipv4/icmp_ratelimit; echo 0 > /proc/sys/net/ipv6/icmp/ratelimit'
tg ip link set lo up; tg ip link set t0 up; tg ip addr add 10.2.0.2/24 dev t0; tg ip route add default via 10.2.0.1
tg ip -6 addr add fd02::2/64 dev t0 nodad; tg ip -6 route add default via fd02::1
tg sh -c 'echo 0 > /proc/sys/net/ipv4/icmp_ratelimit; echo 0 > /proc/sys/net/ipv6/icmp/ratelimit'
nrm() { sed -E 's/[0-9]+\.[0-9]{3} ms/N ms/g'; }
bb traceroute -I -n 10.7.0.9 | nrm
EOF_INNER
unshare -rn bash t_inner.sh
## traceroute blackhole timeouts [timeout=40]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
unshare -n sleep 200 & RT=$!
unshare -n sleep 200 & TG=$!
for i in $(seq 100); do [ "$(readlink /proc/$TG/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && [ "$(readlink /proc/$RT/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
rt() { nsenter -t $RT -n "$@"; }
tg() { nsenter -t $TG -n "$@"; }
ip link add v0 address 02:00:00:00:00:01 type veth peer name r0 address 02:00:00:00:00:02
ip link set r0 netns $RT
ip link add t0 address 02:00:00:00:00:04 type veth peer name r1 address 02:00:00:00:00:03
ip link set t0 netns $TG
ip link set r1 netns $RT
ip link set v0 up; ip addr add 10.1.0.1/24 dev v0; ip route add default via 10.1.0.2
ip -6 addr add fd01::1/64 dev v0 nodad; ip -6 route add default via fd01::2
rt ip link set lo up; rt ip link set r0 up; rt ip link set r1 up
rt ip addr add 10.1.0.2/24 dev r0; rt ip addr add 10.2.0.1/24 dev r1
rt ip -6 addr add fd01::2/64 dev r0 nodad; rt ip route add unreachable 10.4.0.0/24; rt ip route add prohibit 10.5.0.0/24; rt ip route add blackhole 10.6.0.0/24; rt ip -6 route add unreachable fd04::/64; rt ip -6 route add prohibit fd05::/64; rt ip -6 route add blackhole fd06::/64; rt ip -6 addr add fd02::1/64 dev r1 nodad
rt sh -c 'echo 1 > /proc/sys/net/ipv4/ip_forward; echo 1 > /proc/sys/net/ipv6/conf/all/forwarding; echo 0 > /proc/sys/net/ipv4/icmp_ratelimit; echo 0 > /proc/sys/net/ipv6/icmp/ratelimit'
tg ip link set lo up; tg ip link set t0 up; tg ip addr add 10.2.0.2/24 dev t0; tg ip route add default via 10.2.0.1
tg ip -6 addr add fd02::2/64 dev t0 nodad; tg ip -6 route add default via fd02::1
tg sh -c 'echo 0 > /proc/sys/net/ipv4/icmp_ratelimit; echo 0 > /proc/sys/net/ipv6/icmp/ratelimit'
nrm() { sed -E 's/[0-9]+\.[0-9]{3} ms/N ms/g'; }
bb traceroute -n -w 1 -m 3 -q 2 10.6.0.9 | nrm
EOF_INNER
unshare -rn bash t_inner.sh
## traceroute -I blackhole timeouts [timeout=40]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
unshare -n sleep 200 & RT=$!
unshare -n sleep 200 & TG=$!
for i in $(seq 100); do [ "$(readlink /proc/$TG/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && [ "$(readlink /proc/$RT/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
rt() { nsenter -t $RT -n "$@"; }
tg() { nsenter -t $TG -n "$@"; }
ip link add v0 address 02:00:00:00:00:01 type veth peer name r0 address 02:00:00:00:00:02
ip link set r0 netns $RT
ip link add t0 address 02:00:00:00:00:04 type veth peer name r1 address 02:00:00:00:00:03
ip link set t0 netns $TG
ip link set r1 netns $RT
ip link set v0 up; ip addr add 10.1.0.1/24 dev v0; ip route add default via 10.1.0.2
ip -6 addr add fd01::1/64 dev v0 nodad; ip -6 route add default via fd01::2
rt ip link set lo up; rt ip link set r0 up; rt ip link set r1 up
rt ip addr add 10.1.0.2/24 dev r0; rt ip addr add 10.2.0.1/24 dev r1
rt ip -6 addr add fd01::2/64 dev r0 nodad; rt ip route add unreachable 10.4.0.0/24; rt ip route add prohibit 10.5.0.0/24; rt ip route add blackhole 10.6.0.0/24; rt ip -6 route add unreachable fd04::/64; rt ip -6 route add prohibit fd05::/64; rt ip -6 route add blackhole fd06::/64; rt ip -6 addr add fd02::1/64 dev r1 nodad
rt sh -c 'echo 1 > /proc/sys/net/ipv4/ip_forward; echo 1 > /proc/sys/net/ipv6/conf/all/forwarding; echo 0 > /proc/sys/net/ipv4/icmp_ratelimit; echo 0 > /proc/sys/net/ipv6/icmp/ratelimit'
tg ip link set lo up; tg ip link set t0 up; tg ip addr add 10.2.0.2/24 dev t0; tg ip route add default via 10.2.0.1
tg ip -6 addr add fd02::2/64 dev t0 nodad; tg ip -6 route add default via fd02::1
tg sh -c 'echo 0 > /proc/sys/net/ipv4/icmp_ratelimit; echo 0 > /proc/sys/net/ipv6/icmp/ratelimit'
nrm() { sed -E 's/[0-9]+\.[0-9]{3} ms/N ms/g'; }
bb traceroute -I -n -w 1 -m 2 -q 1 10.6.0.9 | nrm
EOF_INNER
unshare -rn bash t_inner.sh
## traceroute6 unreachable [timeout=40]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
unshare -n sleep 200 & RT=$!
unshare -n sleep 200 & TG=$!
for i in $(seq 100); do [ "$(readlink /proc/$TG/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && [ "$(readlink /proc/$RT/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
rt() { nsenter -t $RT -n "$@"; }
tg() { nsenter -t $TG -n "$@"; }
ip link add v0 address 02:00:00:00:00:01 type veth peer name r0 address 02:00:00:00:00:02
ip link set r0 netns $RT
ip link add t0 address 02:00:00:00:00:04 type veth peer name r1 address 02:00:00:00:00:03
ip link set t0 netns $TG
ip link set r1 netns $RT
ip link set v0 up; ip addr add 10.1.0.1/24 dev v0; ip route add default via 10.1.0.2
ip -6 addr add fd01::1/64 dev v0 nodad; ip -6 route add default via fd01::2
rt ip link set lo up; rt ip link set r0 up; rt ip link set r1 up
rt ip addr add 10.1.0.2/24 dev r0; rt ip addr add 10.2.0.1/24 dev r1
rt ip -6 addr add fd01::2/64 dev r0 nodad; rt ip route add unreachable 10.4.0.0/24; rt ip route add prohibit 10.5.0.0/24; rt ip route add blackhole 10.6.0.0/24; rt ip -6 route add unreachable fd04::/64; rt ip -6 route add prohibit fd05::/64; rt ip -6 route add blackhole fd06::/64; rt ip -6 addr add fd02::1/64 dev r1 nodad
rt sh -c 'echo 1 > /proc/sys/net/ipv4/ip_forward; echo 1 > /proc/sys/net/ipv6/conf/all/forwarding; echo 0 > /proc/sys/net/ipv4/icmp_ratelimit; echo 0 > /proc/sys/net/ipv6/icmp/ratelimit'
tg ip link set lo up; tg ip link set t0 up; tg ip addr add 10.2.0.2/24 dev t0; tg ip route add default via 10.2.0.1
tg ip -6 addr add fd02::2/64 dev t0 nodad; tg ip -6 route add default via fd02::1
tg sh -c 'echo 0 > /proc/sys/net/ipv4/icmp_ratelimit; echo 0 > /proc/sys/net/ipv6/icmp/ratelimit'
nrm() { sed -E 's/[0-9]+\.[0-9]{3} ms/N ms/g'; }
bb traceroute6 -n fd04::9 | nrm
EOF_INNER
unshare -rn bash t_inner.sh
## traceroute6 prohibited [timeout=40]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
unshare -n sleep 200 & RT=$!
unshare -n sleep 200 & TG=$!
for i in $(seq 100); do [ "$(readlink /proc/$TG/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && [ "$(readlink /proc/$RT/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
rt() { nsenter -t $RT -n "$@"; }
tg() { nsenter -t $TG -n "$@"; }
ip link add v0 address 02:00:00:00:00:01 type veth peer name r0 address 02:00:00:00:00:02
ip link set r0 netns $RT
ip link add t0 address 02:00:00:00:00:04 type veth peer name r1 address 02:00:00:00:00:03
ip link set t0 netns $TG
ip link set r1 netns $RT
ip link set v0 up; ip addr add 10.1.0.1/24 dev v0; ip route add default via 10.1.0.2
ip -6 addr add fd01::1/64 dev v0 nodad; ip -6 route add default via fd01::2
rt ip link set lo up; rt ip link set r0 up; rt ip link set r1 up
rt ip addr add 10.1.0.2/24 dev r0; rt ip addr add 10.2.0.1/24 dev r1
rt ip -6 addr add fd01::2/64 dev r0 nodad; rt ip route add unreachable 10.4.0.0/24; rt ip route add prohibit 10.5.0.0/24; rt ip route add blackhole 10.6.0.0/24; rt ip -6 route add unreachable fd04::/64; rt ip -6 route add prohibit fd05::/64; rt ip -6 route add blackhole fd06::/64; rt ip -6 addr add fd02::1/64 dev r1 nodad
rt sh -c 'echo 1 > /proc/sys/net/ipv4/ip_forward; echo 1 > /proc/sys/net/ipv6/conf/all/forwarding; echo 0 > /proc/sys/net/ipv4/icmp_ratelimit; echo 0 > /proc/sys/net/ipv6/icmp/ratelimit'
tg ip link set lo up; tg ip link set t0 up; tg ip addr add 10.2.0.2/24 dev t0; tg ip route add default via 10.2.0.1
tg ip -6 addr add fd02::2/64 dev t0 nodad; tg ip -6 route add default via fd02::1
tg sh -c 'echo 0 > /proc/sys/net/ipv4/icmp_ratelimit; echo 0 > /proc/sys/net/ipv6/icmp/ratelimit'
nrm() { sed -E 's/[0-9]+\.[0-9]{3} ms/N ms/g'; }
bb traceroute6 -n fd05::9 | nrm
EOF_INNER
unshare -rn bash t_inner.sh
## traceroute6 blackhole [timeout=40]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
unshare -n sleep 200 & RT=$!
unshare -n sleep 200 & TG=$!
for i in $(seq 100); do [ "$(readlink /proc/$TG/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && [ "$(readlink /proc/$RT/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
rt() { nsenter -t $RT -n "$@"; }
tg() { nsenter -t $TG -n "$@"; }
ip link add v0 address 02:00:00:00:00:01 type veth peer name r0 address 02:00:00:00:00:02
ip link set r0 netns $RT
ip link add t0 address 02:00:00:00:00:04 type veth peer name r1 address 02:00:00:00:00:03
ip link set t0 netns $TG
ip link set r1 netns $RT
ip link set v0 up; ip addr add 10.1.0.1/24 dev v0; ip route add default via 10.1.0.2
ip -6 addr add fd01::1/64 dev v0 nodad; ip -6 route add default via fd01::2
rt ip link set lo up; rt ip link set r0 up; rt ip link set r1 up
rt ip addr add 10.1.0.2/24 dev r0; rt ip addr add 10.2.0.1/24 dev r1
rt ip -6 addr add fd01::2/64 dev r0 nodad; rt ip route add unreachable 10.4.0.0/24; rt ip route add prohibit 10.5.0.0/24; rt ip route add blackhole 10.6.0.0/24; rt ip -6 route add unreachable fd04::/64; rt ip -6 route add prohibit fd05::/64; rt ip -6 route add blackhole fd06::/64; rt ip -6 addr add fd02::1/64 dev r1 nodad
rt sh -c 'echo 1 > /proc/sys/net/ipv4/ip_forward; echo 1 > /proc/sys/net/ipv6/conf/all/forwarding; echo 0 > /proc/sys/net/ipv4/icmp_ratelimit; echo 0 > /proc/sys/net/ipv6/icmp/ratelimit'
tg ip link set lo up; tg ip link set t0 up; tg ip addr add 10.2.0.2/24 dev t0; tg ip route add default via 10.2.0.1
tg ip -6 addr add fd02::2/64 dev t0 nodad; tg ip -6 route add default via fd02::1
tg sh -c 'echo 0 > /proc/sys/net/ipv4/icmp_ratelimit; echo 0 > /proc/sys/net/ipv6/icmp/ratelimit'
nrm() { sed -E 's/[0-9]+\.[0-9]{3} ms/N ms/g'; }
bb traceroute6 -n -w 1 -m 2 -q 1 fd06::9 | nrm
EOF_INNER
unshare -rn bash t_inner.sh
## traceroute -r to a remote host [timeout=40]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
unshare -n sleep 200 & RT=$!
unshare -n sleep 200 & TG=$!
for i in $(seq 100); do [ "$(readlink /proc/$TG/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && [ "$(readlink /proc/$RT/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
rt() { nsenter -t $RT -n "$@"; }
tg() { nsenter -t $TG -n "$@"; }
ip link add v0 address 02:00:00:00:00:01 type veth peer name r0 address 02:00:00:00:00:02
ip link set r0 netns $RT
ip link add t0 address 02:00:00:00:00:04 type veth peer name r1 address 02:00:00:00:00:03
ip link set t0 netns $TG
ip link set r1 netns $RT
ip link set v0 up; ip addr add 10.1.0.1/24 dev v0; ip route add default via 10.1.0.2
ip -6 addr add fd01::1/64 dev v0 nodad; ip -6 route add default via fd01::2
rt ip link set lo up; rt ip link set r0 up; rt ip link set r1 up
rt ip addr add 10.1.0.2/24 dev r0; rt ip addr add 10.2.0.1/24 dev r1
rt ip -6 addr add fd01::2/64 dev r0 nodad; rt ip route add unreachable 10.4.0.0/24; rt ip route add prohibit 10.5.0.0/24; rt ip route add blackhole 10.6.0.0/24; rt ip -6 route add unreachable fd04::/64; rt ip -6 route add prohibit fd05::/64; rt ip -6 route add blackhole fd06::/64; rt ip -6 addr add fd02::1/64 dev r1 nodad
rt sh -c 'echo 1 > /proc/sys/net/ipv4/ip_forward; echo 1 > /proc/sys/net/ipv6/conf/all/forwarding; echo 0 > /proc/sys/net/ipv4/icmp_ratelimit; echo 0 > /proc/sys/net/ipv6/icmp/ratelimit'
tg ip link set lo up; tg ip link set t0 up; tg ip addr add 10.2.0.2/24 dev t0; tg ip route add default via 10.2.0.1
tg ip -6 addr add fd02::2/64 dev t0 nodad; tg ip -6 route add default via fd02::1
tg sh -c 'echo 0 > /proc/sys/net/ipv4/icmp_ratelimit; echo 0 > /proc/sys/net/ipv6/icmp/ratelimit'
nrm() { sed -E 's/[0-9]+\.[0-9]{3} ms/N ms/g'; }
bb traceroute -n -r -q 1 10.2.0.2 2>&1 | nrm; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## traceroute -s source on another interface [timeout=40]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
unshare -n sleep 200 & RT=$!
unshare -n sleep 200 & TG=$!
for i in $(seq 100); do [ "$(readlink /proc/$TG/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && [ "$(readlink /proc/$RT/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
rt() { nsenter -t $RT -n "$@"; }
tg() { nsenter -t $TG -n "$@"; }
ip link add v0 address 02:00:00:00:00:01 type veth peer name r0 address 02:00:00:00:00:02
ip link set r0 netns $RT
ip link add t0 address 02:00:00:00:00:04 type veth peer name r1 address 02:00:00:00:00:03
ip link set t0 netns $TG
ip link set r1 netns $RT
ip link set v0 up; ip addr add 10.1.0.1/24 dev v0; ip route add default via 10.1.0.2
ip -6 addr add fd01::1/64 dev v0 nodad; ip -6 route add default via fd01::2
rt ip link set lo up; rt ip link set r0 up; rt ip link set r1 up
rt ip addr add 10.1.0.2/24 dev r0; rt ip addr add 10.2.0.1/24 dev r1
rt ip -6 addr add fd01::2/64 dev r0 nodad; rt ip route add unreachable 10.4.0.0/24; rt ip route add prohibit 10.5.0.0/24; rt ip route add blackhole 10.6.0.0/24; rt ip -6 route add unreachable fd04::/64; rt ip -6 route add prohibit fd05::/64; rt ip -6 route add blackhole fd06::/64; rt ip -6 addr add fd02::1/64 dev r1 nodad
rt sh -c 'echo 1 > /proc/sys/net/ipv4/ip_forward; echo 1 > /proc/sys/net/ipv6/conf/all/forwarding; echo 0 > /proc/sys/net/ipv4/icmp_ratelimit; echo 0 > /proc/sys/net/ipv6/icmp/ratelimit'
tg ip link set lo up; tg ip link set t0 up; tg ip addr add 10.2.0.2/24 dev t0; tg ip route add default via 10.2.0.1
tg ip -6 addr add fd02::2/64 dev t0 nodad; tg ip -6 route add default via fd02::1
tg sh -c 'echo 0 > /proc/sys/net/ipv4/icmp_ratelimit; echo 0 > /proc/sys/net/ipv6/icmp/ratelimit'
nrm() { sed -E 's/[0-9]+\.[0-9]{3} ms/N ms/g'; }
bb traceroute -n -q 1 -s 10.1.0.1 10.2.0.2 | nrm
EOF_INNER
unshare -rn bash t_inner.sh
## traceroute -i v0 [timeout=40]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
unshare -n sleep 200 & RT=$!
unshare -n sleep 200 & TG=$!
for i in $(seq 100); do [ "$(readlink /proc/$TG/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && [ "$(readlink /proc/$RT/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
rt() { nsenter -t $RT -n "$@"; }
tg() { nsenter -t $TG -n "$@"; }
ip link add v0 address 02:00:00:00:00:01 type veth peer name r0 address 02:00:00:00:00:02
ip link set r0 netns $RT
ip link add t0 address 02:00:00:00:00:04 type veth peer name r1 address 02:00:00:00:00:03
ip link set t0 netns $TG
ip link set r1 netns $RT
ip link set v0 up; ip addr add 10.1.0.1/24 dev v0; ip route add default via 10.1.0.2
ip -6 addr add fd01::1/64 dev v0 nodad; ip -6 route add default via fd01::2
rt ip link set lo up; rt ip link set r0 up; rt ip link set r1 up
rt ip addr add 10.1.0.2/24 dev r0; rt ip addr add 10.2.0.1/24 dev r1
rt ip -6 addr add fd01::2/64 dev r0 nodad; rt ip route add unreachable 10.4.0.0/24; rt ip route add prohibit 10.5.0.0/24; rt ip route add blackhole 10.6.0.0/24; rt ip -6 route add unreachable fd04::/64; rt ip -6 route add prohibit fd05::/64; rt ip -6 route add blackhole fd06::/64; rt ip -6 addr add fd02::1/64 dev r1 nodad
rt sh -c 'echo 1 > /proc/sys/net/ipv4/ip_forward; echo 1 > /proc/sys/net/ipv6/conf/all/forwarding; echo 0 > /proc/sys/net/ipv4/icmp_ratelimit; echo 0 > /proc/sys/net/ipv6/icmp/ratelimit'
tg ip link set lo up; tg ip link set t0 up; tg ip addr add 10.2.0.2/24 dev t0; tg ip route add default via 10.2.0.1
tg ip -6 addr add fd02::2/64 dev t0 nodad; tg ip -6 route add default via fd02::1
tg sh -c 'echo 0 > /proc/sys/net/ipv4/icmp_ratelimit; echo 0 > /proc/sys/net/ipv6/icmp/ratelimit'
nrm() { sed -E 's/[0-9]+\.[0-9]{3} ms/N ms/g'; }
bb traceroute -n -q 1 -i v0 10.2.0.2 | nrm
EOF_INNER
unshare -rn bash t_inner.sh
## traceroute -p with -q [timeout=40]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
unshare -n sleep 200 & RT=$!
unshare -n sleep 200 & TG=$!
for i in $(seq 100); do [ "$(readlink /proc/$TG/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && [ "$(readlink /proc/$RT/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
rt() { nsenter -t $RT -n "$@"; }
tg() { nsenter -t $TG -n "$@"; }
ip link add v0 address 02:00:00:00:00:01 type veth peer name r0 address 02:00:00:00:00:02
ip link set r0 netns $RT
ip link add t0 address 02:00:00:00:00:04 type veth peer name r1 address 02:00:00:00:00:03
ip link set t0 netns $TG
ip link set r1 netns $RT
ip link set v0 up; ip addr add 10.1.0.1/24 dev v0; ip route add default via 10.1.0.2
ip -6 addr add fd01::1/64 dev v0 nodad; ip -6 route add default via fd01::2
rt ip link set lo up; rt ip link set r0 up; rt ip link set r1 up
rt ip addr add 10.1.0.2/24 dev r0; rt ip addr add 10.2.0.1/24 dev r1
rt ip -6 addr add fd01::2/64 dev r0 nodad; rt ip route add unreachable 10.4.0.0/24; rt ip route add prohibit 10.5.0.0/24; rt ip route add blackhole 10.6.0.0/24; rt ip -6 route add unreachable fd04::/64; rt ip -6 route add prohibit fd05::/64; rt ip -6 route add blackhole fd06::/64; rt ip -6 addr add fd02::1/64 dev r1 nodad
rt sh -c 'echo 1 > /proc/sys/net/ipv4/ip_forward; echo 1 > /proc/sys/net/ipv6/conf/all/forwarding; echo 0 > /proc/sys/net/ipv4/icmp_ratelimit; echo 0 > /proc/sys/net/ipv6/icmp/ratelimit'
tg ip link set lo up; tg ip link set t0 up; tg ip addr add 10.2.0.2/24 dev t0; tg ip route add default via 10.2.0.1
tg ip -6 addr add fd02::2/64 dev t0 nodad; tg ip -6 route add default via fd02::1
tg sh -c 'echo 0 > /proc/sys/net/ipv4/icmp_ratelimit; echo 0 > /proc/sys/net/ipv6/icmp/ratelimit'
nrm() { sed -E 's/[0-9]+\.[0-9]{3} ms/N ms/g'; }
bb traceroute -n -p 50000 -q 4 10.2.0.2 | nrm
EOF_INNER
unshare -rn bash t_inner.sh
