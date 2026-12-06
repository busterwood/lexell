## ip no arguments
bb ip
## ip --help
bb ip --help
## ip unknown object
bb ip foo
## ip ambiguous object
bb ip ro
## ip -f without argument
bb ip -f
## ip -f bad family
bb ip -f ipx addr
## ip unknown option
bb ip -x addr
## ip -- ends options
bb ip -- foo
## ipaddr --help
bb ipaddr --help
## iplink --help
bb iplink --help
## ip addr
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
bb ip addr
EOF_INNER
unshare -rn bash t_inner.sh
## ip a show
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
bb ip a show
EOF_INNER
unshare -rn bash t_inner.sh
## ip address list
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
bb ip address list
EOF_INNER
unshare -rn bash t_inner.sh
## ip addr lst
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
bb ip addr lst
EOF_INNER
unshare -rn bash t_inner.sh
## ip -o addr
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
bb ip -o addr
EOF_INNER
unshare -rn bash t_inner.sh
## ip -oneline addr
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
bb ip -oneline addr
EOF_INNER
unshare -rn bash t_inner.sh
## ip -4 addr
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
bb ip -4 addr
EOF_INNER
unshare -rn bash t_inner.sh
## ip -6 addr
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
bb ip -6 addr
EOF_INNER
unshare -rn bash t_inner.sh
## ip -0 addr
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
bb ip -0 addr
EOF_INNER
unshare -rn bash t_inner.sh
## ip -f inet addr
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
bb ip -f inet addr
EOF_INNER
unshare -rn bash t_inner.sh
## ip -family inet6 addr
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
bb ip -family inet6 addr
EOF_INNER
unshare -rn bash t_inner.sh
## ip -f link addr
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
bb ip -f link addr
EOF_INNER
unshare -rn bash t_inner.sh
## ip -o -4 addr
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
bb ip -o -4 addr
EOF_INNER
unshare -rn bash t_inner.sh
## ip addr show dev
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
bb ip addr show dev v0
EOF_INNER
unshare -rn bash t_inner.sh
## ip addr show iface without dev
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
bb ip addr show v0
EOF_INNER
unshare -rn bash t_inner.sh
## ip addr show dev twice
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
bb ip addr show dev v0 dev v1
EOF_INNER
unshare -rn bash t_inner.sh
## ip addr show unknown dev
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
bb ip addr show dev nope; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip addr show up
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
bb ip addr show up
EOF_INNER
unshare -rn bash t_inner.sh
## ip addr show to prefix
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
bb ip addr show to 10.1.0.0/16
EOF_INNER
unshare -rn bash t_inner.sh
## ip addr show to v6 prefix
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
bb ip addr show to fd01::/16
EOF_INNER
unshare -rn bash t_inner.sh
## ip addr show to no match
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
bb ip addr show to 10.9.0.0/16
EOF_INNER
unshare -rn bash t_inner.sh
## ip addr show to bad prefix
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
bb ip addr show to 10.1.0.0/40; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip addr show to missing value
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
bb ip addr show to; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip addr show scope host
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
bb ip addr show scope host
EOF_INNER
unshare -rn bash t_inner.sh
## ip addr show scope global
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
bb ip -4 addr show scope global
EOF_INNER
unshare -rn bash t_inner.sh
## ip addr show scope all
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
bb ip addr show scope all
EOF_INNER
unshare -rn bash t_inner.sh
## ip addr show scope bad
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
bb ip addr show scope bogus; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip addr show scope number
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
bb ip addr show scope 254
EOF_INNER
unshare -rn bash t_inner.sh
## ip addr show label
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
bb ip addr show label 'v*'
EOF_INNER
unshare -rn bash t_inner.sh
## ip addr show label lo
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
bb ip -4 addr show label lo
EOF_INNER
unshare -rn bash t_inner.sh
## ip addr bad command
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
bb ip addr frob; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ipaddr applet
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
bb ipaddr
EOF_INNER
unshare -rn bash t_inner.sh
## ipaddr applet show dev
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
bb ipaddr show dev lo
EOF_INNER
unshare -rn bash t_inner.sh
## ip addr add and show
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
bb ip addr add 10.2.0.1/16 dev d0; echo rc=$?
bb ip addr show dev d0
EOF_INNER
unshare -rn bash t_inner.sh
## ip addr add peer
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
bb ip addr add 10.9.0.1 peer 10.9.0.2/32 dev d0; echo rc=$?
bb ip -4 addr show dev d0
EOF_INNER
unshare -rn bash t_inner.sh
## ip addr add remote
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
bb ip addr add 10.9.0.1 remote 10.9.0.3 dev d0; echo rc=$?
bb ip -4 addr show dev d0
EOF_INNER
unshare -rn bash t_inner.sh
## ip addr add broadcast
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
bb ip addr add 10.3.0.1/24 broadcast 10.3.0.200 dev d0; echo rc=$?
bb ip -4 addr show dev d0
EOF_INNER
unshare -rn bash t_inner.sh
## ip addr add brd plus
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
bb ip addr add 10.3.0.1/22 brd + dev d0; echo rc=$?
bb ip -4 addr show dev d0
EOF_INNER
unshare -rn bash t_inner.sh
## ip addr add brd minus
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
bb ip addr add 10.3.0.1/22 brd - dev d0; echo rc=$?
bb ip -4 addr show dev d0
EOF_INNER
unshare -rn bash t_inner.sh
## ip addr add brd plus slash 31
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
bb ip addr add 10.3.0.1/31 brd + dev d0; echo rc=$?
bb ip -4 addr show dev d0
EOF_INNER
unshare -rn bash t_inner.sh
## ip addr add brd plus v6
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
bb ip addr add fd09::1/64 brd + dev d0; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip addr add broadcast twice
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
bb ip addr add 10.3.0.1/24 broadcast 10.3.0.255 brd 10.3.0.254 dev d0; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip addr add anycast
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
bb ip addr add fd09::1/64 anycast fd09::5 dev d0 nodad; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip addr add label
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
bb ip addr add 10.4.0.1/24 label d0:x dev d0; echo rc=$?
bb ip -4 addr show dev d0
bb ip -4 addr show label 'd0:*'
EOF_INNER
unshare -rn bash t_inner.sh
## ip addr add label mismatch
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
bb ip addr add 10.4.0.1/24 label foo dev d0; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip addr add scope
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
bb ip addr add 10.4.0.1/24 scope link dev d0; echo rc=$?
bb ip -4 addr show dev d0
EOF_INNER
unshare -rn bash t_inner.sh
## ip addr add scope bad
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
bb ip addr add 10.4.0.1/24 scope nope dev d0; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip addr add loopback default scope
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
bb ip addr add 127.0.0.2/8 dev d0; echo rc=$?
bb ip -4 addr show dev d0
EOF_INNER
unshare -rn bash t_inner.sh
## ip addr add lifetimes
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
bb ip addr add 10.5.0.1/24 valid_lft 1000 preferred_lft 500 dev d0; echo rc=$?
bb ip -4 addr show dev d0 | sed -E 's/lft [0-9]+sec/lft Nsec/g'
EOF_INNER
unshare -rn bash t_inner.sh
## ip addr add valid_lft forever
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
bb ip addr add 10.5.0.1/24 valid_lft forever preferred_lft 0 dev d0; echo rc=$?
bb ip -4 addr show dev d0 | sed -E 's/lft [0-9]+sec/lft Nsec/g'
EOF_INNER
unshare -rn bash t_inner.sh
## ip addr add valid_lft zero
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
bb ip addr add 10.5.0.1/24 valid_lft 0 dev d0; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip addr add preferred over valid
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
bb ip addr add 10.5.0.1/24 valid_lft 10 preferred_lft 20 dev d0; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip addr add valid_lft bad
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
bb ip addr add 10.5.0.1/24 valid_lft x dev d0; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip addr add valid_lft twice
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
bb ip addr add 10.5.0.1/24 valid_lft 5 valid_lft 6 dev d0; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip addr add preferred_lft twice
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
bb ip addr add 10.5.0.1/24 preferred_lft 5 preferred_lft 6 dev d0; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip addr add noprefixroute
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
bb ip addr add 10.6.0.1/24 noprefixroute dev d0; echo rc=$?
bb ip -4 addr show dev d0
EOF_INNER
unshare -rn bash t_inner.sh
## ip addr add local keyword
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
bb ip addr add local 10.7.0.1/24 dev d0; echo rc=$?
bb ip -4 addr show dev d0
EOF_INNER
unshare -rn bash t_inner.sh
## ip addr add local twice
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
bb ip addr add 10.7.0.1/24 10.7.0.2/24 dev d0; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip addr add peer twice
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
bb ip addr add 10.7.0.1 peer 10.7.0.2 peer 10.7.0.3 dev d0; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip addr add without dev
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
bb ip addr add 10.7.0.1/24; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip addr add unknown dev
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
bb ip addr add 10.7.0.1/24 dev nope; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip addr add bad address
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
bb ip addr add 10.7.0.300/24 dev d0; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip addr add bad prefix length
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
bb ip addr add 10.7.0.1/33 dev d0; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip addr add netmask form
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
bb ip addr add 10.7.0.1/255.255.0.0 dev d0; echo rc=$?
bb ip -4 addr show dev d0
EOF_INNER
unshare -rn bash t_inner.sh
## ip addr add bad netmask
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
bb ip addr add 10.7.0.1/255.0.255.0 dev d0; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip addr add exists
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
bb ip addr add 10.1.0.1/24 dev v0; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip addr add v6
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
bb ip addr add fd02::7/64 dev d0 nodad; echo rc=$?
bb ip -6 addr show dev d0
EOF_INNER
unshare -rn bash t_inner.sh
## ip addr add missing dev value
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
bb ip addr add 10.7.0.1/24 dev; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip addr add -6 with v4 address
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
bb ip -6 addr add 10.7.0.1/24 dev d0; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip addr add -4 with v6 address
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
bb ip -4 addr add fd02::1/64 dev d0; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip addr add default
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
bb ip addr add default dev d0; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip addr add all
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
bb ip addr add all dev d0; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip addr change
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
bb ip addr add 10.8.0.1/24 dev d0
bb ip addr change 10.8.0.1/24 valid_lft 300 dev d0; echo rc=$?
bb ip -4 addr show dev d0 | sed -E 's/lft [0-9]+sec/lft Nsec/g'
EOF_INNER
unshare -rn bash t_inner.sh
## ip addr chg missing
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
bb ip addr chg 10.8.0.9/24 dev d0; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip addr replace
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
bb ip addr replace 10.8.0.1/24 dev d0; echo rc=$?
bb ip addr replace 10.8.0.1/24 dev d0; echo rc=$?
bb ip -4 addr show dev d0
EOF_INNER
unshare -rn bash t_inner.sh
## ip addr delete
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
bb ip addr del 10.1.0.1/24 dev v0; echo rc=$?
bb ip -4 addr show dev v0
EOF_INNER
unshare -rn bash t_inner.sh
## ip addr delete missing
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
bb ip addr del 10.1.0.9/24 dev v0; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip addr delete without prefix len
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
bb ip addr add 10.8.0.1/24 dev d0
bb ip addr delete 10.8.0.1 dev d0; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip addr flush dev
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
bb ip addr add 10.8.0.1/24 dev d0
bb ip addr add 10.8.1.1/24 dev d0
bb ip addr flush dev d0; echo rc=$?
bb ip addr show dev d0
EOF_INNER
unshare -rn bash t_inner.sh
## ip addr flush no args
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
bb ip addr flush; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip addr flush -4 dev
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
bb ip -4 addr flush dev v0; echo rc=$?
bb ip addr show dev v0
EOF_INNER
unshare -rn bash t_inner.sh
## ip addr flush to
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
bb ip addr add 10.8.0.1/24 dev d0
bb ip addr add 10.9.0.1/24 dev d0
bb ip addr flush to 10.8.0.0/16; echo rc=$?
bb ip -4 addr show dev d0
EOF_INNER
unshare -rn bash t_inner.sh
## ip addr flush -f link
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
bb ip -f link addr flush dev d0; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip addr flush label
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
bb ip addr add 10.8.0.1/24 label d0:a dev d0
bb ip addr add 10.9.0.1/24 dev d0
bb ip addr flush label d0:a; echo rc=$?
bb ip -4 addr show dev d0
EOF_INNER
unshare -rn bash t_inner.sh
## ip addr flush many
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
for i in $(seq 1 200); do ip addr add 10.20.$((i/250)).$((i%250+1))/32 dev d0; done
bb ip addr flush dev d0; echo rc=$?
bb ip -4 addr show dev d0
EOF_INNER
unshare -rn bash t_inner.sh
## ip addr secondary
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
bb ip addr add 10.8.0.1/24 dev d0
bb ip addr add 10.8.0.2/24 dev d0
bb ip -4 addr show dev d0
EOF_INNER
unshare -rn bash t_inner.sh
## ip -o addr with secondary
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
bb ip addr add 10.8.0.1/24 dev d0
bb ip addr add 10.8.0.2/24 dev d0
bb ip -o -4 addr show dev d0
EOF_INNER
unshare -rn bash t_inner.sh
## ip link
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
bb ip link
EOF_INNER
unshare -rn bash t_inner.sh
## ip link show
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
bb ip link show
EOF_INNER
unshare -rn bash t_inner.sh
## ip link list dev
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
bb ip link list dev v0
EOF_INNER
unshare -rn bash t_inner.sh
## ip link lst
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
bb ip link lst v1
EOF_INNER
unshare -rn bash t_inner.sh
## ip -o link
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
bb ip -o link
EOF_INNER
unshare -rn bash t_inner.sh
## ip link show up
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
bb ip link show up
EOF_INNER
unshare -rn bash t_inner.sh
## ip link show unknown dev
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
bb ip link show nope; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip link bad command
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
bb ip link frob; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## iplink applet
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
bb iplink
EOF_INNER
unshare -rn bash t_inner.sh
## ip link set up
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
bb ip link set d0 up; echo rc=$?
bb ip link show d0
EOF_INNER
unshare -rn bash t_inner.sh
## ip link set dev up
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
bb ip link set dev v1 up; echo rc=$?
bb ip link show
EOF_INNER
unshare -rn bash t_inner.sh
## ip link set down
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
bb ip link set v0 down; echo rc=$?
bb ip link show v0
EOF_INNER
unshare -rn bash t_inner.sh
## ip link set without dev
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
bb ip link set up; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip link set unknown dev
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
bb ip link set nope up; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip link set dev twice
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
bb ip link set dev d0 dev v0; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip link set mtu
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
bb ip link set d0 mtu 1400; echo rc=$?
bb ip link show d0
EOF_INNER
unshare -rn bash t_inner.sh
## ip link set mtu bad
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
bb ip link set d0 mtu x; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip link set mtu twice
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
bb ip link set d0 mtu 1400 mtu 1300; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip link set mtu too big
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
bb ip link set v0 mtu 99999999; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip link set qlen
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
bb ip link set d0 qlen 50; echo rc=$?
bb ip link show d0
EOF_INNER
unshare -rn bash t_inner.sh
## ip link set qlen twice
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
bb ip link set d0 qlen 5 qlen 6; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip link set name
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
bb ip link set d0 name d9; echo rc=$?
bb ip link show d9
EOF_INNER
unshare -rn bash t_inner.sh
## ip link set name same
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
bb ip link set d0 name d0; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip link set name while up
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
bb ip link set v0 name v9; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip link set name then mtu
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
bb ip link set d0 name d9 mtu 1280; echo rc=$?
bb ip link show d9
EOF_INNER
unshare -rn bash t_inner.sh
## ip link set multicast off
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
bb ip link set d0 multicast off; echo rc=$?
bb ip link show d0
EOF_INNER
unshare -rn bash t_inner.sh
## ip link set multicast on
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
bb ip link set d0 multicast on; echo rc=$?
bb ip link show d0
EOF_INNER
unshare -rn bash t_inner.sh
## ip link set multicast bad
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
bb ip link set d0 multicast maybe; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip link set arp on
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
bb ip link set d0 arp on; echo rc=$?
bb ip link show d0
EOF_INNER
unshare -rn bash t_inner.sh
## ip link set arp off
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
bb ip link set v1 arp off; echo rc=$?
bb ip link show v1
EOF_INNER
unshare -rn bash t_inner.sh
## ip link set arp bad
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
bb ip link set d0 arp x; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip link set promisc on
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
bb ip link set d0 promisc on; echo rc=$?
bb ip link show d0
EOF_INNER
unshare -rn bash t_inner.sh
## ip link set promisc bad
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
bb ip link set d0 promisc 1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip link set address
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
bb ip link set d0 address 02:00:00:00:00:09; echo rc=$?
bb ip link show d0
EOF_INNER
unshare -rn bash t_inner.sh
## ip link set addr short keyword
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
bb ip link set d0 addr 2:0:0:0:0:a; echo rc=$?
bb ip link show d0
EOF_INNER
unshare -rn bash t_inner.sh
## ip link set address bad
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
bb ip link set d0 address 02:zz:00:00:00:09; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip link set address short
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
bb ip link set d0 address 02:00:00; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip link set address long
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
bb ip link set d0 address 02:00:00:00:00:00:01; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip link set address dotted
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
bb ip link set d0 address 1.2.3.4; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip link set address on loopback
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
bb ip link set lo address 02:00:00:00:00:09; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip link set master and nomaster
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
ip link add br0 type bridge
bb ip link set d0 master br0; echo rc=$?
bb ip link show d0
bb ip link set d0 nomaster; echo rc=$?
bb ip link show d0
EOF_INNER
unshare -rn bash t_inner.sh
## ip link set master unknown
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
bb ip link set d0 master nope; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip link set master not a master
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
bb ip link set d0 master v1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip link set netns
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
unshare -n sleep 100 & P=$!
for i in $(seq 100); do [ "$(readlink /proc/$P/ns/net)" != "$(readlink /proc/$$/ns/net)" ] && break; sleep 0.05; done
bb ip link set d0 netns $P; echo rc=$?
bb ip link show d0; echo rc=$?
nsenter -t $P -n ip -o link show d0 | cut -d: -f2
kill $P
EOF_INNER
unshare -rn bash t_inner.sh
## ip link set netns bad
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
bb ip link set d0 netns abc; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip link set netns no such pid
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
bb ip link set d0 netns 999999; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip link set type bad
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
bb ip link set d0 type foo; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip link set type can on dummy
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
bb ip link set d0 type can bitrate 125000; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip link set type can bad bitrate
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
bb ip link set d0 type can bitrate x; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip link set type can sample-point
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
bb ip link set d0 type can sample-point 0.875; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip link set type can sample-point bad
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
bb ip link set d0 type can sample-point 2x; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip link set type can sample-point negative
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
bb ip link set d0 type can sample-point -1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip link set type can dsample-point bad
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
bb ip link set d0 type can dsample-point zz; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip link set type can tq bad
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
bb ip link set d0 type can tq -; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip link set type can dsjw bad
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
bb ip link set d0 type can dsjw q; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip link set type can loopback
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
bb ip link set d0 type can loopback on; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip link set type can loopback garbage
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
bb ip link set d0 type can loopback maybe; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip link set type can restart-ms bad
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
bb ip link set d0 type can restart-ms x; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip link set type can termination bad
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
bb ip link set d0 type can termination 70000; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip link set type can missing value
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
bb ip link set d0 type can bitrate; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip link set type can restart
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
bb ip link set d0 type can restart; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip link set type can unknown keyword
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
bb ip link set d0 type can bogus 1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip link set type can short dev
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
ip link add x type dummy
bb ip link set x type can; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip link set type can unknown dev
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
bb ip link set nope type can; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip link set missing value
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
bb ip link set d0 mtu; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip link add dummy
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
bb ip link add d1 type dummy; echo rc=$?
bb ip link show d1 | head -1
EOF_INNER
unshare -rn bash t_inner.sh
## ip link add name dummy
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
bb ip link add name d1 type dummy; echo rc=$?
bb ip link show d1 | head -1
EOF_INNER
unshare -rn bash t_inner.sh
## ip link add dev dummy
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
bb ip link add dev d1 type dummy; echo rc=$?
bb ip link show d1 | head -1
EOF_INNER
unshare -rn bash t_inner.sh
## ip link add dev twice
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
bb ip link add dev d1 dev d2 type dummy; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip link add with address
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
bb ip link add d1 address 02:00:00:00:00:44 type dummy; echo rc=$?
bb ip link show d1
EOF_INNER
unshare -rn bash t_inner.sh
## ip link add with bad address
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
bb ip link add d1 address 02:00:xx type dummy; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip link add with dotted address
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
bb ip link add d1 address 1.2.3.4 type dummy; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip link add exists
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
bb ip link add d0 type dummy; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip link add no type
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
bb ip link add d1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip link add bad type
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
bb ip link add d1 type nosuchtype; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip link add long name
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
bb ip link add abcdefghijklmnop type dummy; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip link add 15 char name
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
bb ip link add abcdefghijklmno type dummy; echo rc=$?
bb ip -o link show abcdefghijklmno | cut -d: -f2
EOF_INNER
unshare -rn bash t_inner.sh
## ip link add veth with peer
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
bb ip link add va type veth peer name vb; echo rc=$?
bb ip -o link | cut -d: -f2 | tr -d ' '
EOF_INNER
unshare -rn bash t_inner.sh
## ip link add vlan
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
bb ip link add link d0 name d0.5 type vlan id 5; echo rc=$?
bb ip link show d0.5
EOF_INNER
unshare -rn bash t_inner.sh
## ip link add vlan protocol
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
bb ip link add link d0 name d0.6 type vlan id 6 protocol 802.1AD; echo rc=$?
ip -d link show d0.6 | grep -o 'vlan protocol [^ ]* id [0-9]*'
EOF_INNER
unshare -rn bash t_inner.sh
## ip link add vlan bad protocol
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
bb ip link add link d0 name d0.6 type vlan id 6 protocol ABC; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip link add vlan flags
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
bb ip link add link d0 name d0.7 type vlan id 7 reorder_hdr off gvrp on mvrp off loose_binding on; echo rc=$?
ip -d link show d0.7 | grep -o '<[A-Z_,]*>' | tail -1
EOF_INNER
unshare -rn bash t_inner.sh
## ip link add vlan bad flag value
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
bb ip link add link d0 name d0.7 type vlan id 7 gvrp maybe; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip link add vlan bad keyword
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
bb ip link add link d0 name d0.7 type vlan foo 1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip link add vlan bad id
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
bb ip link add link d0 name d0.7 type vlan id 70000; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip link add vlan missing value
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
bb ip link add link d0 name d0.7 type vlan id; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip link add vlan unknown link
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
bb ip link add link nope name d0.7 type vlan id 7; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip link add vrf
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
bb ip link add vr type vrf table 10; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip link add vrf bad keyword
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
bb ip link add vr type vrf tab 10; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip link add vrf bad table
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
bb ip link add vr type vrf table x; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip link add type with args unknown kind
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
bb ip link add d1 type dummy foo bar; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip link delete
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
bb ip link delete d0; echo rc=$?
bb ip -o link | cut -d: -f2 | tr -d ' '
EOF_INNER
unshare -rn bash t_inner.sh
## ip link del dev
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
bb ip link del dev d0; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip link delete unknown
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
bb ip link delete nope; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip link delete no dev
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
bb ip link delete; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip link delete lo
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
bb ip link delete lo; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip link add missing name value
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
bb ip link add name; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
