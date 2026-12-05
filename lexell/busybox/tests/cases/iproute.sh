## iproute --help
bb iproute --help
## ip route
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route
EOF_INNER
unshare -rn bash t_inner.sh
## ip r
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip r
EOF_INNER
unshare -rn bash t_inner.sh
## ip ro
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip ro
EOF_INNER
unshare -rn bash t_inner.sh
## ip route show
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route show
EOF_INNER
unshare -rn bash t_inner.sh
## ip route list
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route list
EOF_INNER
unshare -rn bash t_inner.sh
## iproute applet
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb iproute
EOF_INNER
unshare -rn bash t_inner.sh
## iproute applet show
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb iproute show
EOF_INNER
unshare -rn bash t_inner.sh
## ip -4 route
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip -4 route
EOF_INNER
unshare -rn bash t_inner.sh
## ip -6 route
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip -6 route
EOF_INNER
unshare -rn bash t_inner.sh
## ip -o route
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip -o -6 route
EOF_INNER
unshare -rn bash t_inner.sh
## ip route show table all
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route show table all
EOF_INNER
unshare -rn bash t_inner.sh
## ip route show table local
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route show table local
EOF_INNER
unshare -rn bash t_inner.sh
## ip -6 route show table local
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip -6 route show table local
EOF_INNER
unshare -rn bash t_inner.sh
## ip route show table main
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route show table main
EOF_INNER
unshare -rn bash t_inner.sh
## ip route show table number
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route show table 255
EOF_INNER
unshare -rn bash t_inner.sh
## ip route show table bad
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route show table nope; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip route show table cache
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route show table cache; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip -6 route show table cache
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip -6 route show table cache; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip route show cache
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route show cache; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip route show dev
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route show dev d0
EOF_INNER
unshare -rn bash t_inner.sh
## ip route show oif
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route show oif v0
EOF_INNER
unshare -rn bash t_inner.sh
## ip route show dev unknown
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route show dev nope; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip route show iif
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route show iif v0
EOF_INNER
unshare -rn bash t_inner.sh
## ip route show via
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
ip route add 10.7.0.0/16 via 10.2.0.2
bb ip route show via 10.2.0.2
EOF_INNER
unshare -rn bash t_inner.sh
## ip route show protocol
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route show protocol kernel
EOF_INNER
unshare -rn bash t_inner.sh
## ip route show protocol all
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route show protocol all
EOF_INNER
unshare -rn bash t_inner.sh
## ip route show protocol bad
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route show protocol nope; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip route show scope link
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route show scope link
EOF_INNER
unshare -rn bash t_inner.sh
## ip route show scope all
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route show scope all
EOF_INNER
unshare -rn bash t_inner.sh
## ip route show scope bad
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route show scope nope; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip route show to
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route show to 10.1.0.0/24
EOF_INNER
unshare -rn bash t_inner.sh
## ip route show prefix
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route show 10.2.0.0/24
EOF_INNER
unshare -rn bash t_inner.sh
## ip route show to root
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route show to root 10.0.0.0/8
EOF_INNER
unshare -rn bash t_inner.sh
## ip route show root
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route show root 10.1.0.0/16
EOF_INNER
unshare -rn bash t_inner.sh
## ip route show to match
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route show to match 10.1.0.77
EOF_INNER
unshare -rn bash t_inner.sh
## ip route show match
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route show match 10.2.0.9/32
EOF_INNER
unshare -rn bash t_inner.sh
## ip route show to exact
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route show to exact 10.1.0.0/24
EOF_INNER
unshare -rn bash t_inner.sh
## ip route show exact
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route show exact 10.1.0.0/16
EOF_INNER
unshare -rn bash t_inner.sh
## ip route show from
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
ip route add 10.8.0.0/16 from 10.1.0.0/24 dev v0 2>/dev/null
bb ip -6 route show from ::/0
EOF_INNER
unshare -rn bash t_inner.sh
## ip route show from root
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip -6 route show from root ::/0
EOF_INNER
unshare -rn bash t_inner.sh
## ip route show from match
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route show from match 10.0.0.0/8
EOF_INNER
unshare -rn bash t_inner.sh
## ip route show from exact
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route show from exact 0.0.0.0/0
EOF_INNER
unshare -rn bash t_inner.sh
## ip route show bad prefix
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route show 10.1.0.0/99; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip route show missing value
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route show dev; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip route add
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route add 10.5.0.0/16 dev d0; echo rc=$?
bb ip route
EOF_INNER
unshare -rn bash t_inner.sh
## ip route a
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route a 10.5.0.0/16 dev d0; echo rc=$?
bb ip route show 10.5.0.0/16
EOF_INNER
unshare -rn bash t_inner.sh
## ip route add via
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route add 10.5.0.0/16 via 10.2.0.7; echo rc=$?
bb ip route
EOF_INNER
unshare -rn bash t_inner.sh
## ip route add default
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route add default via 10.1.0.2; echo rc=$?
bb ip route
EOF_INNER
unshare -rn bash t_inner.sh
## ip route add via dev
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route add 10.5.0.0/16 via 10.2.0.7 dev d0; echo rc=$?
bb ip route
EOF_INNER
unshare -rn bash t_inner.sh
## ip route add src
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route add 10.5.0.0/16 dev d0 src 10.2.0.1; echo rc=$?
bb ip route
EOF_INNER
unshare -rn bash t_inner.sh
## ip route add metric
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route add 10.5.0.0/16 dev d0 metric 77; echo rc=$?
bb ip route
EOF_INNER
unshare -rn bash t_inner.sh
## ip route add metric bad
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route add 10.5.0.0/16 dev d0 metric x; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip route add mtu
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route add 10.5.0.0/16 dev d0 mtu 1300; echo rc=$?
ip route show 10.5.0.0/16
EOF_INNER
unshare -rn bash t_inner.sh
## ip route add mtu lock
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route add 10.5.0.0/16 dev d0 mtu lock 1300; echo rc=$?
ip route show 10.5.0.0/16
EOF_INNER
unshare -rn bash t_inner.sh
## ip route add advmss
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route add 10.5.0.0/16 dev d0 advmss 1000; echo rc=$?
ip route show 10.5.0.0/16
EOF_INNER
unshare -rn bash t_inner.sh
## ip route add advmss lock
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route add 10.5.0.0/16 dev d0 advmss lock 1000 mtu 1400; echo rc=$?
ip route show 10.5.0.0/16
EOF_INNER
unshare -rn bash t_inner.sh
## ip route add mtu bad
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route add 10.5.0.0/16 dev d0 mtu x; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip route add mtu lock missing
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route add 10.5.0.0/16 dev d0 mtu lock; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip route add scope
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route add 10.5.0.0/16 dev d0 scope host; echo rc=$?
bb ip route
EOF_INNER
unshare -rn bash t_inner.sh
## ip route add scope bad
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route add 10.5.0.0/16 dev d0 scope x; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip route add protocol
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route add 10.5.0.0/16 dev d0 protocol static; echo rc=$?
ip route show 10.5.0.0/16
EOF_INNER
unshare -rn bash t_inner.sh
## ip route add protocol number
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route add 10.5.0.0/16 dev d0 proto 99; echo rc=$?
ip route show 10.5.0.0/16
EOF_INNER
unshare -rn bash t_inner.sh
## ip route add protocol bad
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route add 10.5.0.0/16 dev d0 protocol x; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip route add table
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route add 10.5.0.0/16 dev d0 table 100; echo rc=$?
bb ip route show table 100
bb ip route show table all | grep 10.5
EOF_INNER
unshare -rn bash t_inner.sh
## ip route add table big
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route add 10.5.0.0/16 dev d0 table 1000; echo rc=$?
bb ip route show table 1000
bb ip route show table all | grep 10.5
EOF_INNER
unshare -rn bash t_inner.sh
## ip route add table too big
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route add 10.5.0.0/16 dev d0 table 5000; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip route add table name
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route add 10.5.0.0/16 dev d0 table local; echo rc=$?
bb ip route show table local | grep 10.5
EOF_INNER
unshare -rn bash t_inner.sh
## ip route add oif
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route add 10.5.0.0/16 oif d0; echo rc=$?
bb ip route show 10.5.0.0/16
EOF_INNER
unshare -rn bash t_inner.sh
## ip route add to
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route add to 10.5.0.0/16 dev d0; echo rc=$?
bb ip route show 10.5.0.0/16
EOF_INNER
unshare -rn bash t_inner.sh
## ip route add to twice
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route add 10.5.0.0/16 10.6.0.0/16 dev d0; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip route add onlink
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route add 10.5.0.0/16 via 10.9.9.9 dev d0 onlink; echo rc=$?
bb ip route show 10.5.0.0/16
EOF_INNER
unshare -rn bash t_inner.sh
## ip route add unreachable
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route add unreachable 10.5.0.0/16; echo rc=$?
bb ip route
EOF_INNER
unshare -rn bash t_inner.sh
## ip route add prohibit
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route add prohibit 10.5.0.0/16; echo rc=$?
bb ip route
EOF_INNER
unshare -rn bash t_inner.sh
## ip route add blackhole
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route add blackhole 10.5.0.0/16; echo rc=$?
bb ip route
EOF_INNER
unshare -rn bash t_inner.sh
## ip route add throw
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route add throw 10.5.0.0/16; echo rc=$?
bb ip route
EOF_INNER
unshare -rn bash t_inner.sh
## ip route add local
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route add local 10.5.0.1 dev d0; echo rc=$?
bb ip route show table local | grep 10.5
EOF_INNER
unshare -rn bash t_inner.sh
## ip route add broadcast
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route add broadcast 10.5.0.255 dev d0 table local; echo rc=$?
bb ip route show table local | grep 10.5
EOF_INNER
unshare -rn bash t_inner.sh
## ip route add type number
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route add 7 10.5.0.0/16 dev d0; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip route add type then missing
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route add unreachable; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip route add nat
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route add nat 10.5.0.1 via 10.2.0.9; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip route add type ambiguous
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route add u 10.5.0.0/16 dev d0; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip route add v6
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip -6 route add fd05::/64 dev d0; echo rc=$?
bb ip -6 route show fd05::/64
EOF_INNER
unshare -rn bash t_inner.sh
## ip route add v6 via
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route add fd05::/64 via fd02::5; echo rc=$?
bb ip -6 route
EOF_INNER
unshare -rn bash t_inner.sh
## ip route add v6 unreachable
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route add unreachable fd05::/64; echo rc=$?
bb ip -6 route
EOF_INNER
unshare -rn bash t_inner.sh
## ip route add host route
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route add 10.5.0.1 dev d0; echo rc=$?
bb ip route
EOF_INNER
unshare -rn bash t_inner.sh
## ip route add exists
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route add 10.2.0.0/24 dev d0; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip route add no dev
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route add 10.5.0.0/16; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip route add unknown dev
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route add 10.5.0.0/16 dev nope; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip route add unreachable gateway
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route add 10.5.0.0/16 via 10.99.0.1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip route add bad prefix
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route add 10.5.0.0/40 dev d0; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip route add bad via
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route add 10.5.0.0/16 via x.y; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip route add missing via value
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route add 10.5.0.0/16 via; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip route append
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route add 10.5.0.0/16 dev d0 metric 5
bb ip route append 10.5.0.0/16 dev v0 metric 5; echo rc=$?
bb ip route show 10.5.0.0/16
EOF_INNER
unshare -rn bash t_inner.sh
## ip route prepend
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route add 10.5.0.0/16 dev d0
bb ip route prepend 10.5.0.0/16 dev v0; echo rc=$?
bb ip route show 10.5.0.0/16
EOF_INNER
unshare -rn bash t_inner.sh
## ip route change
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route add 10.5.0.0/16 dev d0
bb ip route change 10.5.0.0/16 dev v0; echo rc=$?
bb ip route show 10.5.0.0/16
EOF_INNER
unshare -rn bash t_inner.sh
## ip route chg missing
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route chg 10.5.0.0/16 dev v0; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip route replace
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route replace 10.5.0.0/16 dev d0; echo rc=$?
bb ip route replace 10.5.0.0/16 dev v0; echo rc=$?
bb ip route show 10.5.0.0/16
EOF_INNER
unshare -rn bash t_inner.sh
## ip route test
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route test 10.5.0.0/16 dev d0; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip route delete
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route add 10.5.0.0/16 dev d0
bb ip route del 10.5.0.0/16; echo rc=$?
bb ip route
EOF_INNER
unshare -rn bash t_inner.sh
## ip route delete with dev
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route add 10.5.0.0/16 dev d0
bb ip route delete 10.5.0.0/16 dev d0; echo rc=$?
bb ip route
EOF_INNER
unshare -rn bash t_inner.sh
## ip route delete missing
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route delete 10.5.0.0/16; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip route delete default
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route add default via 10.1.0.2
bb ip route delete default; echo rc=$?
bb ip route
EOF_INNER
unshare -rn bash t_inner.sh
## ip route bad command
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route frob; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip route flush no args
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route flush; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip route flush dev
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route add 10.5.0.0/16 dev d0
bb ip route add 10.6.0.0/16 dev d0
bb ip route flush dev d0; echo rc=$?
bb ip route
EOF_INNER
unshare -rn bash t_inner.sh
## ip route flush table main
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route add 10.5.0.0/16 dev d0
bb ip route flush table main; echo rc=$?
bb ip route; bb ip -6 route
EOF_INNER
unshare -rn bash t_inner.sh
## ip -6 route flush dev
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip -6 route flush dev d0; echo rc=$?
bb ip -6 route
EOF_INNER
unshare -rn bash t_inner.sh
## ip route flush to prefix
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route add 10.5.0.0/16 dev d0
bb ip route add 10.5.1.0/24 dev d0
bb ip route add 10.6.0.0/16 dev d0
bb ip route flush root 10.5.0.0/16; echo rc=$?
bb ip route
EOF_INNER
unshare -rn bash t_inner.sh
## ip route flush cache
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route flush cache; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip route flush table cache
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route flush table cache; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip -6 route flush cache
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip -6 route flush cache; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip route flush many
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
for i in $(seq 1 300); do ip route add 10.30.$((i/250)).$((i%250))/32 dev d0; done
bb ip route flush dev d0; echo rc=$?
bb ip route | wc -l
EOF_INNER
unshare -rn bash t_inner.sh
## ip route get
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route get 10.2.0.5; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip route get to
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route get to 10.1.0.5; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip route get local
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route get 10.2.0.1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip route get from
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route get 10.2.0.5 from 10.1.0.1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip route get iif
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route get 10.2.0.5 from 10.1.0.7 iif v0; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip route get oif
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route get 10.2.0.5 oif v0; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip route get dev
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route get 10.2.0.5 dev d0; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip route get notify
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route get 10.2.0.5 notify; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip route get connected
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route get 10.2.0.5 connected; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip route get connected with from
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route get 10.2.0.5 from 10.2.0.1 connected; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip route get v6
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route get fd02::9; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip route get unreachable
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route get 10.77.0.1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip route get blackhole
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
ip route add blackhole 10.66.0.0/16
bb ip route get 10.66.0.1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip route get no destination
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route get; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip route get default
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route get default; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip route get prefix
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route get 10.2.0.0/24; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip route get unknown dev
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route get 10.2.0.5 dev nope; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip route get bad address
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route get 10.2.0.500; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip route get missing from value
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
bb ip route get 10.2.0.5 from; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip route expires shown
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
sysctl -qw net.ipv6.conf.all.addr_gen_mode=1 net.ipv6.conf.default.addr_gen_mode=1 2>/dev/null
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link set v0 up
ip addr add 10.1.0.1/24 dev v0
ip addr add fd01::1/64 dev v0 nodad
ip link set v1 up
ip link set d0 up
ip addr add 10.2.0.1/24 dev d0
ip addr add fd02::1/64 dev d0 nodad
ip -6 route add fd07::/64 dev d0 expires 300
bb ip -6 route show fd07::/64
EOF_INNER
unshare -rn bash t_inner.sh
