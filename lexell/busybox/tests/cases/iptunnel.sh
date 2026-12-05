## iptunnel --help
bb iptunnel --help
## ip tunnel
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
bb ip tunnel; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip tunnel show
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
bb ip tunnel show; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip tunl list
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
bb ip tunl list; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## iptunnel applet
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
bb iptunnel; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip tunnel show sit0
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
bb ip tunnel show sit0; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip tunnel show name
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
bb ip tunnel show name sit0; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip tunnel show mode sit
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
bb ip tunnel show mode sit; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip tunnel show mode ipip
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
bb ip tunnel show mode ipip; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip tunnel show mode gre
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
bb ip tunnel show mode gre; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip tunnel show unknown name
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
bb ip tunnel show nope; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip tunnel show not a tunnel
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
bb ip tunnel show d0; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip tunnel bad command
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
bb ip tunnel frob; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip tunnel add sit
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
bb ip tunnel add t6 mode sit remote 10.9.0.1 local 10.2.0.1; echo rc=$?
bb ip tunnel show
bb ip tunnel show t6
EOF_INNER
unshare -rn bash t_inner.sh
## ip tunnel add sit ttl tos dev
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
bb ip tunnel add t6 mode sit remote 10.9.0.1 ttl 64 tos 0x10 dev d0; echo rc=$?
bb ip tunnel show t6
EOF_INNER
unshare -rn bash t_inner.sh
## ip tunnel add sit tos inherit
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
bb ip tunnel add t6 mode ipv6/ip remote any local any ttl inherit tos inherit; echo rc=$?
bb ip tunnel show t6
EOF_INNER
unshare -rn bash t_inner.sh
## ip tunnel add sit dsfield inherit and value
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
bb ip tunnel add t6 mode sit remote 10.9.0.1 dsfield 0x21; echo rc=$?
bb ip tunnel show t6
EOF_INNER
unshare -rn bash t_inner.sh
## ip tunnel add sit nopmtudisc
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
bb ip tunnel add t6 mode sit remote 10.9.0.1 nopmtudisc; echo rc=$?
bb ip tunnel show t6
EOF_INNER
unshare -rn bash t_inner.sh
## ip tunnel add nopmtudisc with ttl
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
bb ip tunnel add t6 mode sit remote 10.9.0.1 ttl 5 nopmtudisc; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip tunnel add pmtudisc again
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
bb ip tunnel add t6 mode sit remote 10.9.0.1 ttl 5 nopmtudisc pmtudisc; echo rc=$?
bb ip tunnel show t6
EOF_INNER
unshare -rn bash t_inner.sh
## ip tunnel add name guessed sit
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
bb ip tunnel add sit5 remote 10.9.0.5; echo rc=$?
bb ip tunnel show sit5
EOF_INNER
unshare -rn bash t_inner.sh
## ip tunnel add no mode
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
bb ip tunnel add tx remote 10.9.0.5; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip tunnel add mode bad
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
bb ip tunnel add tx mode foo; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip tunnel add two modes
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
bb ip tunnel add tx mode sit mode gre; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip tunnel add same mode twice
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
bb ip tunnel add t6 mode sit mode ipv6/ip remote 10.9.0.6; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip tunnel add sit with key
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
bb ip tunnel add t6 mode sit key 5; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip tunnel add ipip with okey
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
bb ip tunnel add t6 mode ipip okey 1.2.3.4; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip tunnel add ipip
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
bb ip tunnel add t4 mode ipip remote 10.9.0.1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip tunnel add gre
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
bb ip tunnel add tg mode gre remote 10.9.0.1 key 7 seq csum; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip tunnel add gre multicast without local
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
bb ip tunnel add tg mode gre remote 224.1.1.1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip tunnel add bad key
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
bb ip tunnel add tg mode gre key x; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip tunnel add bad ikey
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
bb ip tunnel add tg mode gre ikey x; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip tunnel add bad okey
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
bb ip tunnel add tg mode gre okey 1.2.3; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip tunnel add bad ttl
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
bb ip tunnel add t6 mode sit ttl 300; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip tunnel add bad ttl word
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
bb ip tunnel add t6 mode sit ttl x; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip tunnel add bad tos
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
bb ip tunnel add t6 mode sit tos x; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip tunnel add bad remote
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
bb ip tunnel add t6 mode sit remote 10.1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip tunnel add bad local
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
bb ip tunnel add t6 mode sit local x; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip tunnel add unknown dev
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
bb ip tunnel add t6 mode sit dev nope; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip tunnel add name twice
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
bb ip tunnel add t6 name t7 mode sit; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip tunnel add exists
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
bb ip tunnel add t6 mode sit remote 10.9.0.1
bb ip tunnel add t6 mode sit remote 10.9.0.1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip tunnel add missing value
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
bb ip tunnel add t6 mode; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip tunnel change
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
bb ip tunnel add t6 mode sit remote 10.9.0.1
bb ip tunnel change t6 mode sit remote 10.9.0.2 ttl 9; echo rc=$?
bb ip tunnel show t6
EOF_INNER
unshare -rn bash t_inner.sh
## ip tunnel change keeps old
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
bb ip tunnel add t6 mode sit remote 10.9.0.1 ttl 33
bb ip tunnel change t6 local 10.2.0.1; echo rc=$?
bb ip tunnel show t6
EOF_INNER
unshare -rn bash t_inner.sh
## ip tunnel change missing
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
bb ip tunnel change t9 mode sit remote 10.9.0.2; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip tunnel delete
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
bb ip tunnel add t6 mode sit remote 10.9.0.1
bb ip tunnel del t6; echo rc=$?
bb ip tunnel show
EOF_INNER
unshare -rn bash t_inner.sh
## ip tunnel delete with mode
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
bb ip tunnel add t6 mode sit remote 10.9.0.1
bb ip tunnel delete t6 mode sit; echo rc=$?
bb ip tunnel show
EOF_INNER
unshare -rn bash t_inner.sh
## ip tunnel delete missing
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
bb ip tunnel delete t9; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip tunnel delete no name
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
bb ip tunnel delete; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip tunnel show filters
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
bb ip tunnel add t6 mode sit remote 10.9.0.1 local 10.2.0.1
bb ip tunnel add t7 mode sit remote 10.9.0.2
bb ip tunnel show remote 10.9.0.2; echo rc=$?
bb ip tunnel show local 10.2.0.1; echo rc=$?
bb ip tunnel show dev d0; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip -o tunnel show
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
bb ip tunnel add t6 mode sit remote 10.9.0.1
bb ip -o tunnel show t6
EOF_INNER
unshare -rn bash t_inner.sh
## ip tunnel show sit by mode name
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
bb ip tunnel add t6 mode sit remote 10.9.0.1
bb ip tunnel show mode sit name t6
EOF_INNER
unshare -rn bash t_inner.sh
