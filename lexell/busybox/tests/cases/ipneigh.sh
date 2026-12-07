## ipneigh --help
bb ipneigh --help
## ip neigh
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
for i in 1 2 3 4 5 6; do ip neigh add 10.1.0.1$i lladdr 02:00:00:00:01:0$i dev v0 nud permanent; done
ip neigh add 10.1.0.30 lladdr 02:00:00:00:01:30 dev v0 nud stale
ip neigh add 10.1.0.31 lladdr 02:00:00:00:01:31 dev v0 nud reachable
ip neigh add 10.1.0.32 lladdr 02:00:00:00:01:32 dev v0 nud noarp
ip neigh add 10.1.0.33 lladdr 02:00:00:00:01:33 dev v0 nud stale router 2>/dev/null
ip neigh add fd01::20 lladdr 02:00:00:00:02:20 dev v0 nud permanent
ip neigh add fd01::21 lladdr 02:00:00:00:02:21 dev v0 nud stale router
ip neigh add proxy 10.1.0.99 dev v0
ip neigh add 10.1.0.40 lladdr 02:00:00:00:01:40 dev v1 nud permanent
bb ip neigh | sort
EOF_INNER
unshare -rn bash t_inner.sh
## ip n
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
for i in 1 2 3 4 5 6; do ip neigh add 10.1.0.1$i lladdr 02:00:00:00:01:0$i dev v0 nud permanent; done
ip neigh add 10.1.0.30 lladdr 02:00:00:00:01:30 dev v0 nud stale
ip neigh add 10.1.0.31 lladdr 02:00:00:00:01:31 dev v0 nud reachable
ip neigh add 10.1.0.32 lladdr 02:00:00:00:01:32 dev v0 nud noarp
ip neigh add 10.1.0.33 lladdr 02:00:00:00:01:33 dev v0 nud stale router 2>/dev/null
ip neigh add fd01::20 lladdr 02:00:00:00:02:20 dev v0 nud permanent
ip neigh add fd01::21 lladdr 02:00:00:00:02:21 dev v0 nud stale router
ip neigh add proxy 10.1.0.99 dev v0
ip neigh add 10.1.0.40 lladdr 02:00:00:00:01:40 dev v1 nud permanent
bb ip n | sort
EOF_INNER
unshare -rn bash t_inner.sh
## ip neigh show
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
for i in 1 2 3 4 5 6; do ip neigh add 10.1.0.1$i lladdr 02:00:00:00:01:0$i dev v0 nud permanent; done
ip neigh add 10.1.0.30 lladdr 02:00:00:00:01:30 dev v0 nud stale
ip neigh add 10.1.0.31 lladdr 02:00:00:00:01:31 dev v0 nud reachable
ip neigh add 10.1.0.32 lladdr 02:00:00:00:01:32 dev v0 nud noarp
ip neigh add 10.1.0.33 lladdr 02:00:00:00:01:33 dev v0 nud stale router 2>/dev/null
ip neigh add fd01::20 lladdr 02:00:00:00:02:20 dev v0 nud permanent
ip neigh add fd01::21 lladdr 02:00:00:00:02:21 dev v0 nud stale router
ip neigh add proxy 10.1.0.99 dev v0
ip neigh add 10.1.0.40 lladdr 02:00:00:00:01:40 dev v1 nud permanent
bb ip neigh show | sort
EOF_INNER
unshare -rn bash t_inner.sh
## ipneigh applet
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
for i in 1 2 3 4 5 6; do ip neigh add 10.1.0.1$i lladdr 02:00:00:00:01:0$i dev v0 nud permanent; done
ip neigh add 10.1.0.30 lladdr 02:00:00:00:01:30 dev v0 nud stale
ip neigh add 10.1.0.31 lladdr 02:00:00:00:01:31 dev v0 nud reachable
ip neigh add 10.1.0.32 lladdr 02:00:00:00:01:32 dev v0 nud noarp
ip neigh add 10.1.0.33 lladdr 02:00:00:00:01:33 dev v0 nud stale router 2>/dev/null
ip neigh add fd01::20 lladdr 02:00:00:00:02:20 dev v0 nud permanent
ip neigh add fd01::21 lladdr 02:00:00:00:02:21 dev v0 nud stale router
ip neigh add proxy 10.1.0.99 dev v0
ip neigh add 10.1.0.40 lladdr 02:00:00:00:01:40 dev v1 nud permanent
bb ipneigh | sort
EOF_INNER
unshare -rn bash t_inner.sh
## ip -4 neigh
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
for i in 1 2 3 4 5 6; do ip neigh add 10.1.0.1$i lladdr 02:00:00:00:01:0$i dev v0 nud permanent; done
ip neigh add 10.1.0.30 lladdr 02:00:00:00:01:30 dev v0 nud stale
ip neigh add 10.1.0.31 lladdr 02:00:00:00:01:31 dev v0 nud reachable
ip neigh add 10.1.0.32 lladdr 02:00:00:00:01:32 dev v0 nud noarp
ip neigh add 10.1.0.33 lladdr 02:00:00:00:01:33 dev v0 nud stale router 2>/dev/null
ip neigh add fd01::20 lladdr 02:00:00:00:02:20 dev v0 nud permanent
ip neigh add fd01::21 lladdr 02:00:00:00:02:21 dev v0 nud stale router
ip neigh add proxy 10.1.0.99 dev v0
ip neigh add 10.1.0.40 lladdr 02:00:00:00:01:40 dev v1 nud permanent
bb ip -4 neigh | sort
EOF_INNER
unshare -rn bash t_inner.sh
## ip -6 neigh
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
for i in 1 2 3 4 5 6; do ip neigh add 10.1.0.1$i lladdr 02:00:00:00:01:0$i dev v0 nud permanent; done
ip neigh add 10.1.0.30 lladdr 02:00:00:00:01:30 dev v0 nud stale
ip neigh add 10.1.0.31 lladdr 02:00:00:00:01:31 dev v0 nud reachable
ip neigh add 10.1.0.32 lladdr 02:00:00:00:01:32 dev v0 nud noarp
ip neigh add 10.1.0.33 lladdr 02:00:00:00:01:33 dev v0 nud stale router 2>/dev/null
ip neigh add fd01::20 lladdr 02:00:00:00:02:20 dev v0 nud permanent
ip neigh add fd01::21 lladdr 02:00:00:00:02:21 dev v0 nud stale router
ip neigh add proxy 10.1.0.99 dev v0
ip neigh add 10.1.0.40 lladdr 02:00:00:00:01:40 dev v1 nud permanent
bb ip -6 neigh | sort
EOF_INNER
unshare -rn bash t_inner.sh
## ip neigh show dev
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
for i in 1 2 3 4 5 6; do ip neigh add 10.1.0.1$i lladdr 02:00:00:00:01:0$i dev v0 nud permanent; done
ip neigh add 10.1.0.30 lladdr 02:00:00:00:01:30 dev v0 nud stale
ip neigh add 10.1.0.31 lladdr 02:00:00:00:01:31 dev v0 nud reachable
ip neigh add 10.1.0.32 lladdr 02:00:00:00:01:32 dev v0 nud noarp
ip neigh add 10.1.0.33 lladdr 02:00:00:00:01:33 dev v0 nud stale router 2>/dev/null
ip neigh add fd01::20 lladdr 02:00:00:00:02:20 dev v0 nud permanent
ip neigh add fd01::21 lladdr 02:00:00:00:02:21 dev v0 nud stale router
ip neigh add proxy 10.1.0.99 dev v0
ip neigh add 10.1.0.40 lladdr 02:00:00:00:01:40 dev v1 nud permanent
bb ip neigh show dev v1
EOF_INNER
unshare -rn bash t_inner.sh
## ip neigh show dev unknown
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
for i in 1 2 3 4 5 6; do ip neigh add 10.1.0.1$i lladdr 02:00:00:00:01:0$i dev v0 nud permanent; done
ip neigh add 10.1.0.30 lladdr 02:00:00:00:01:30 dev v0 nud stale
ip neigh add 10.1.0.31 lladdr 02:00:00:00:01:31 dev v0 nud reachable
ip neigh add 10.1.0.32 lladdr 02:00:00:00:01:32 dev v0 nud noarp
ip neigh add 10.1.0.33 lladdr 02:00:00:00:01:33 dev v0 nud stale router 2>/dev/null
ip neigh add fd01::20 lladdr 02:00:00:00:02:20 dev v0 nud permanent
ip neigh add fd01::21 lladdr 02:00:00:00:02:21 dev v0 nud stale router
ip neigh add proxy 10.1.0.99 dev v0
ip neigh add 10.1.0.40 lladdr 02:00:00:00:01:40 dev v1 nud permanent
bb ip neigh show dev nope; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip neigh show to
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
for i in 1 2 3 4 5 6; do ip neigh add 10.1.0.1$i lladdr 02:00:00:00:01:0$i dev v0 nud permanent; done
ip neigh add 10.1.0.30 lladdr 02:00:00:00:01:30 dev v0 nud stale
ip neigh add 10.1.0.31 lladdr 02:00:00:00:01:31 dev v0 nud reachable
ip neigh add 10.1.0.32 lladdr 02:00:00:00:01:32 dev v0 nud noarp
ip neigh add 10.1.0.33 lladdr 02:00:00:00:01:33 dev v0 nud stale router 2>/dev/null
ip neigh add fd01::20 lladdr 02:00:00:00:02:20 dev v0 nud permanent
ip neigh add fd01::21 lladdr 02:00:00:00:02:21 dev v0 nud stale router
ip neigh add proxy 10.1.0.99 dev v0
ip neigh add 10.1.0.40 lladdr 02:00:00:00:01:40 dev v1 nud permanent
bb ip neigh show to 10.1.0.12
EOF_INNER
unshare -rn bash t_inner.sh
## ip neigh show prefix
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
for i in 1 2 3 4 5 6; do ip neigh add 10.1.0.1$i lladdr 02:00:00:00:01:0$i dev v0 nud permanent; done
ip neigh add 10.1.0.30 lladdr 02:00:00:00:01:30 dev v0 nud stale
ip neigh add 10.1.0.31 lladdr 02:00:00:00:01:31 dev v0 nud reachable
ip neigh add 10.1.0.32 lladdr 02:00:00:00:01:32 dev v0 nud noarp
ip neigh add 10.1.0.33 lladdr 02:00:00:00:01:33 dev v0 nud stale router 2>/dev/null
ip neigh add fd01::20 lladdr 02:00:00:00:02:20 dev v0 nud permanent
ip neigh add fd01::21 lladdr 02:00:00:00:02:21 dev v0 nud stale router
ip neigh add proxy 10.1.0.99 dev v0
ip neigh add 10.1.0.40 lladdr 02:00:00:00:01:40 dev v1 nud permanent
bb ip neigh show 10.1.0.30/31 | sort
EOF_INNER
unshare -rn bash t_inner.sh
## ip neigh show v6 prefix
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
for i in 1 2 3 4 5 6; do ip neigh add 10.1.0.1$i lladdr 02:00:00:00:01:0$i dev v0 nud permanent; done
ip neigh add 10.1.0.30 lladdr 02:00:00:00:01:30 dev v0 nud stale
ip neigh add 10.1.0.31 lladdr 02:00:00:00:01:31 dev v0 nud reachable
ip neigh add 10.1.0.32 lladdr 02:00:00:00:01:32 dev v0 nud noarp
ip neigh add 10.1.0.33 lladdr 02:00:00:00:01:33 dev v0 nud stale router 2>/dev/null
ip neigh add fd01::20 lladdr 02:00:00:00:02:20 dev v0 nud permanent
ip neigh add fd01::21 lladdr 02:00:00:00:02:21 dev v0 nud stale router
ip neigh add proxy 10.1.0.99 dev v0
ip neigh add 10.1.0.40 lladdr 02:00:00:00:01:40 dev v1 nud permanent
bb ip neigh show fd01::/64 | sort
EOF_INNER
unshare -rn bash t_inner.sh
## ip neigh show nud permanent
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
for i in 1 2 3 4 5 6; do ip neigh add 10.1.0.1$i lladdr 02:00:00:00:01:0$i dev v0 nud permanent; done
ip neigh add 10.1.0.30 lladdr 02:00:00:00:01:30 dev v0 nud stale
ip neigh add 10.1.0.31 lladdr 02:00:00:00:01:31 dev v0 nud reachable
ip neigh add 10.1.0.32 lladdr 02:00:00:00:01:32 dev v0 nud noarp
ip neigh add 10.1.0.33 lladdr 02:00:00:00:01:33 dev v0 nud stale router 2>/dev/null
ip neigh add fd01::20 lladdr 02:00:00:00:02:20 dev v0 nud permanent
ip neigh add fd01::21 lladdr 02:00:00:00:02:21 dev v0 nud stale router
ip neigh add proxy 10.1.0.99 dev v0
ip neigh add 10.1.0.40 lladdr 02:00:00:00:01:40 dev v1 nud permanent
bb ip neigh show nud permanent | sort
EOF_INNER
unshare -rn bash t_inner.sh
## ip neigh show nud stale
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
for i in 1 2 3 4 5 6; do ip neigh add 10.1.0.1$i lladdr 02:00:00:00:01:0$i dev v0 nud permanent; done
ip neigh add 10.1.0.30 lladdr 02:00:00:00:01:30 dev v0 nud stale
ip neigh add 10.1.0.31 lladdr 02:00:00:00:01:31 dev v0 nud reachable
ip neigh add 10.1.0.32 lladdr 02:00:00:00:01:32 dev v0 nud noarp
ip neigh add 10.1.0.33 lladdr 02:00:00:00:01:33 dev v0 nud stale router 2>/dev/null
ip neigh add fd01::20 lladdr 02:00:00:00:02:20 dev v0 nud permanent
ip neigh add fd01::21 lladdr 02:00:00:00:02:21 dev v0 nud stale router
ip neigh add proxy 10.1.0.99 dev v0
ip neigh add 10.1.0.40 lladdr 02:00:00:00:01:40 dev v1 nud permanent
bb ip neigh show nud stale | sort
EOF_INNER
unshare -rn bash t_inner.sh
## ip neigh show nud noarp
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
for i in 1 2 3 4 5 6; do ip neigh add 10.1.0.1$i lladdr 02:00:00:00:01:0$i dev v0 nud permanent; done
ip neigh add 10.1.0.30 lladdr 02:00:00:00:01:30 dev v0 nud stale
ip neigh add 10.1.0.31 lladdr 02:00:00:00:01:31 dev v0 nud reachable
ip neigh add 10.1.0.32 lladdr 02:00:00:00:01:32 dev v0 nud noarp
ip neigh add 10.1.0.33 lladdr 02:00:00:00:01:33 dev v0 nud stale router 2>/dev/null
ip neigh add fd01::20 lladdr 02:00:00:00:02:20 dev v0 nud permanent
ip neigh add fd01::21 lladdr 02:00:00:00:02:21 dev v0 nud stale router
ip neigh add proxy 10.1.0.99 dev v0
ip neigh add 10.1.0.40 lladdr 02:00:00:00:01:40 dev v1 nud permanent
bb ip neigh show nud noarp
EOF_INNER
unshare -rn bash t_inner.sh
## ip neigh show nud none
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
for i in 1 2 3 4 5 6; do ip neigh add 10.1.0.1$i lladdr 02:00:00:00:01:0$i dev v0 nud permanent; done
ip neigh add 10.1.0.30 lladdr 02:00:00:00:01:30 dev v0 nud stale
ip neigh add 10.1.0.31 lladdr 02:00:00:00:01:31 dev v0 nud reachable
ip neigh add 10.1.0.32 lladdr 02:00:00:00:01:32 dev v0 nud noarp
ip neigh add 10.1.0.33 lladdr 02:00:00:00:01:33 dev v0 nud stale router 2>/dev/null
ip neigh add fd01::20 lladdr 02:00:00:00:02:20 dev v0 nud permanent
ip neigh add fd01::21 lladdr 02:00:00:00:02:21 dev v0 nud stale router
ip neigh add proxy 10.1.0.99 dev v0
ip neigh add 10.1.0.40 lladdr 02:00:00:00:01:40 dev v1 nud permanent
bb ip neigh show nud none
EOF_INNER
unshare -rn bash t_inner.sh
## ip neigh show nud all
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
for i in 1 2 3 4 5 6; do ip neigh add 10.1.0.1$i lladdr 02:00:00:00:01:0$i dev v0 nud permanent; done
ip neigh add 10.1.0.30 lladdr 02:00:00:00:01:30 dev v0 nud stale
ip neigh add 10.1.0.31 lladdr 02:00:00:00:01:31 dev v0 nud reachable
ip neigh add 10.1.0.32 lladdr 02:00:00:00:01:32 dev v0 nud noarp
ip neigh add 10.1.0.33 lladdr 02:00:00:00:01:33 dev v0 nud stale router 2>/dev/null
ip neigh add fd01::20 lladdr 02:00:00:00:02:20 dev v0 nud permanent
ip neigh add fd01::21 lladdr 02:00:00:00:02:21 dev v0 nud stale router
ip neigh add proxy 10.1.0.99 dev v0
ip neigh add 10.1.0.40 lladdr 02:00:00:00:01:40 dev v1 nud permanent
bb ip neigh show nud all | sort
EOF_INNER
unshare -rn bash t_inner.sh
## ip neigh show nud two
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
for i in 1 2 3 4 5 6; do ip neigh add 10.1.0.1$i lladdr 02:00:00:00:01:0$i dev v0 nud permanent; done
ip neigh add 10.1.0.30 lladdr 02:00:00:00:01:30 dev v0 nud stale
ip neigh add 10.1.0.31 lladdr 02:00:00:00:01:31 dev v0 nud reachable
ip neigh add 10.1.0.32 lladdr 02:00:00:00:01:32 dev v0 nud noarp
ip neigh add 10.1.0.33 lladdr 02:00:00:00:01:33 dev v0 nud stale router 2>/dev/null
ip neigh add fd01::20 lladdr 02:00:00:00:02:20 dev v0 nud permanent
ip neigh add fd01::21 lladdr 02:00:00:00:02:21 dev v0 nud stale router
ip neigh add proxy 10.1.0.99 dev v0
ip neigh add 10.1.0.40 lladdr 02:00:00:00:01:40 dev v1 nud permanent
bb ip neigh show nud stale nud reachable | sort
EOF_INNER
unshare -rn bash t_inner.sh
## ip neigh show nud prefix
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
for i in 1 2 3 4 5 6; do ip neigh add 10.1.0.1$i lladdr 02:00:00:00:01:0$i dev v0 nud permanent; done
ip neigh add 10.1.0.30 lladdr 02:00:00:00:01:30 dev v0 nud stale
ip neigh add 10.1.0.31 lladdr 02:00:00:00:01:31 dev v0 nud reachable
ip neigh add 10.1.0.32 lladdr 02:00:00:00:01:32 dev v0 nud noarp
ip neigh add 10.1.0.33 lladdr 02:00:00:00:01:33 dev v0 nud stale router 2>/dev/null
ip neigh add fd01::20 lladdr 02:00:00:00:02:20 dev v0 nud permanent
ip neigh add fd01::21 lladdr 02:00:00:00:02:21 dev v0 nud stale router
ip neigh add proxy 10.1.0.99 dev v0
ip neigh add 10.1.0.40 lladdr 02:00:00:00:01:40 dev v1 nud permanent
bb ip neigh show nud perm | sort
EOF_INNER
unshare -rn bash t_inner.sh
## ip neigh show nud bad
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
for i in 1 2 3 4 5 6; do ip neigh add 10.1.0.1$i lladdr 02:00:00:00:01:0$i dev v0 nud permanent; done
ip neigh add 10.1.0.30 lladdr 02:00:00:00:01:30 dev v0 nud stale
ip neigh add 10.1.0.31 lladdr 02:00:00:00:01:31 dev v0 nud reachable
ip neigh add 10.1.0.32 lladdr 02:00:00:00:01:32 dev v0 nud noarp
ip neigh add 10.1.0.33 lladdr 02:00:00:00:01:33 dev v0 nud stale router 2>/dev/null
ip neigh add fd01::20 lladdr 02:00:00:00:02:20 dev v0 nud permanent
ip neigh add fd01::21 lladdr 02:00:00:00:02:21 dev v0 nud stale router
ip neigh add proxy 10.1.0.99 dev v0
ip neigh add 10.1.0.40 lladdr 02:00:00:00:01:40 dev v1 nud permanent
bb ip neigh show nud bogus; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip neigh show nud missing
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
for i in 1 2 3 4 5 6; do ip neigh add 10.1.0.1$i lladdr 02:00:00:00:01:0$i dev v0 nud permanent; done
ip neigh add 10.1.0.30 lladdr 02:00:00:00:01:30 dev v0 nud stale
ip neigh add 10.1.0.31 lladdr 02:00:00:00:01:31 dev v0 nud reachable
ip neigh add 10.1.0.32 lladdr 02:00:00:00:01:32 dev v0 nud noarp
ip neigh add 10.1.0.33 lladdr 02:00:00:00:01:33 dev v0 nud stale router 2>/dev/null
ip neigh add fd01::20 lladdr 02:00:00:00:02:20 dev v0 nud permanent
ip neigh add fd01::21 lladdr 02:00:00:00:02:21 dev v0 nud stale router
ip neigh add proxy 10.1.0.99 dev v0
ip neigh add 10.1.0.40 lladdr 02:00:00:00:01:40 dev v1 nud permanent
bb ip neigh show nud; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip neigh show bad prefix
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
for i in 1 2 3 4 5 6; do ip neigh add 10.1.0.1$i lladdr 02:00:00:00:01:0$i dev v0 nud permanent; done
ip neigh add 10.1.0.30 lladdr 02:00:00:00:01:30 dev v0 nud stale
ip neigh add 10.1.0.31 lladdr 02:00:00:00:01:31 dev v0 nud reachable
ip neigh add 10.1.0.32 lladdr 02:00:00:00:01:32 dev v0 nud noarp
ip neigh add 10.1.0.33 lladdr 02:00:00:00:01:33 dev v0 nud stale router 2>/dev/null
ip neigh add fd01::20 lladdr 02:00:00:00:02:20 dev v0 nud permanent
ip neigh add fd01::21 lladdr 02:00:00:00:02:21 dev v0 nud stale router
ip neigh add proxy 10.1.0.99 dev v0
ip neigh add 10.1.0.40 lladdr 02:00:00:00:01:40 dev v1 nud permanent
bb ip neigh show 10.1.0.0/99; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip neigh bad command
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
for i in 1 2 3 4 5 6; do ip neigh add 10.1.0.1$i lladdr 02:00:00:00:01:0$i dev v0 nud permanent; done
ip neigh add 10.1.0.30 lladdr 02:00:00:00:01:30 dev v0 nud stale
ip neigh add 10.1.0.31 lladdr 02:00:00:00:01:31 dev v0 nud reachable
ip neigh add 10.1.0.32 lladdr 02:00:00:00:01:32 dev v0 nud noarp
ip neigh add 10.1.0.33 lladdr 02:00:00:00:01:33 dev v0 nud stale router 2>/dev/null
ip neigh add fd01::20 lladdr 02:00:00:00:02:20 dev v0 nud permanent
ip neigh add fd01::21 lladdr 02:00:00:00:02:21 dev v0 nud stale router
ip neigh add proxy 10.1.0.99 dev v0
ip neigh add 10.1.0.40 lladdr 02:00:00:00:01:40 dev v1 nud permanent
bb ip neigh frob; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip neigh flush no args
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
for i in 1 2 3 4 5 6; do ip neigh add 10.1.0.1$i lladdr 02:00:00:00:01:0$i dev v0 nud permanent; done
ip neigh add 10.1.0.30 lladdr 02:00:00:00:01:30 dev v0 nud stale
ip neigh add 10.1.0.31 lladdr 02:00:00:00:01:31 dev v0 nud reachable
ip neigh add 10.1.0.32 lladdr 02:00:00:00:01:32 dev v0 nud noarp
ip neigh add 10.1.0.33 lladdr 02:00:00:00:01:33 dev v0 nud stale router 2>/dev/null
ip neigh add fd01::20 lladdr 02:00:00:00:02:20 dev v0 nud permanent
ip neigh add fd01::21 lladdr 02:00:00:00:02:21 dev v0 nud stale router
ip neigh add proxy 10.1.0.99 dev v0
ip neigh add 10.1.0.40 lladdr 02:00:00:00:01:40 dev v1 nud permanent
bb ip neigh flush; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip neigh flush dev
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
for i in 1 2 3 4 5 6; do ip neigh add 10.1.0.1$i lladdr 02:00:00:00:01:0$i dev v0 nud permanent; done
ip neigh add 10.1.0.30 lladdr 02:00:00:00:01:30 dev v0 nud stale
ip neigh add 10.1.0.31 lladdr 02:00:00:00:01:31 dev v0 nud reachable
ip neigh add 10.1.0.32 lladdr 02:00:00:00:01:32 dev v0 nud noarp
ip neigh add 10.1.0.33 lladdr 02:00:00:00:01:33 dev v0 nud stale router 2>/dev/null
ip neigh add fd01::20 lladdr 02:00:00:00:02:20 dev v0 nud permanent
ip neigh add fd01::21 lladdr 02:00:00:00:02:21 dev v0 nud stale router
ip neigh add proxy 10.1.0.99 dev v0
ip neigh add 10.1.0.40 lladdr 02:00:00:00:01:40 dev v1 nud permanent
bb ip neigh flush dev v0 | sort; echo rc=${PIPESTATUS[0]}
bb ip neigh show nud all | sort
EOF_INNER
unshare -rn bash t_inner.sh
## ip neigh flush nud all
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
for i in 1 2 3 4 5 6; do ip neigh add 10.1.0.1$i lladdr 02:00:00:00:01:0$i dev v0 nud permanent; done
ip neigh add 10.1.0.30 lladdr 02:00:00:00:01:30 dev v0 nud stale
ip neigh add 10.1.0.31 lladdr 02:00:00:00:01:31 dev v0 nud reachable
ip neigh add 10.1.0.32 lladdr 02:00:00:00:01:32 dev v0 nud noarp
ip neigh add 10.1.0.33 lladdr 02:00:00:00:01:33 dev v0 nud stale router 2>/dev/null
ip neigh add fd01::20 lladdr 02:00:00:00:02:20 dev v0 nud permanent
ip neigh add fd01::21 lladdr 02:00:00:00:02:21 dev v0 nud stale router
ip neigh add proxy 10.1.0.99 dev v0
ip neigh add 10.1.0.40 lladdr 02:00:00:00:01:40 dev v1 nud permanent
bb ip neigh flush nud all | sort; echo rc=${PIPESTATUS[0]}
bb ip neigh show nud all | sort
EOF_INNER
unshare -rn bash t_inner.sh
## ip neigh flush nud permanent
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
for i in 1 2 3 4 5 6; do ip neigh add 10.1.0.1$i lladdr 02:00:00:00:01:0$i dev v0 nud permanent; done
ip neigh add 10.1.0.30 lladdr 02:00:00:00:01:30 dev v0 nud stale
ip neigh add 10.1.0.31 lladdr 02:00:00:00:01:31 dev v0 nud reachable
ip neigh add 10.1.0.32 lladdr 02:00:00:00:01:32 dev v0 nud noarp
ip neigh add 10.1.0.33 lladdr 02:00:00:00:01:33 dev v0 nud stale router 2>/dev/null
ip neigh add fd01::20 lladdr 02:00:00:00:02:20 dev v0 nud permanent
ip neigh add fd01::21 lladdr 02:00:00:00:02:21 dev v0 nud stale router
ip neigh add proxy 10.1.0.99 dev v0
ip neigh add 10.1.0.40 lladdr 02:00:00:00:01:40 dev v1 nud permanent
bb ip neigh flush nud permanent | sort; echo rc=${PIPESTATUS[0]}
bb ip neigh show nud all | sort
EOF_INNER
unshare -rn bash t_inner.sh
## ip neigh flush to
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
for i in 1 2 3 4 5 6; do ip neigh add 10.1.0.1$i lladdr 02:00:00:00:01:0$i dev v0 nud permanent; done
ip neigh add 10.1.0.30 lladdr 02:00:00:00:01:30 dev v0 nud stale
ip neigh add 10.1.0.31 lladdr 02:00:00:00:01:31 dev v0 nud reachable
ip neigh add 10.1.0.32 lladdr 02:00:00:00:01:32 dev v0 nud noarp
ip neigh add 10.1.0.33 lladdr 02:00:00:00:01:33 dev v0 nud stale router 2>/dev/null
ip neigh add fd01::20 lladdr 02:00:00:00:02:20 dev v0 nud permanent
ip neigh add fd01::21 lladdr 02:00:00:00:02:21 dev v0 nud stale router
ip neigh add proxy 10.1.0.99 dev v0
ip neigh add 10.1.0.40 lladdr 02:00:00:00:01:40 dev v1 nud permanent
bb ip neigh flush to 10.1.0.30; echo rc=$?
bb ip neigh show | sort
EOF_INNER
unshare -rn bash t_inner.sh
## ip neigh flush nothing
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
for i in 1 2 3 4 5 6; do ip neigh add 10.1.0.1$i lladdr 02:00:00:00:01:0$i dev v0 nud permanent; done
ip neigh add 10.1.0.30 lladdr 02:00:00:00:01:30 dev v0 nud stale
ip neigh add 10.1.0.31 lladdr 02:00:00:00:01:31 dev v0 nud reachable
ip neigh add 10.1.0.32 lladdr 02:00:00:00:01:32 dev v0 nud noarp
ip neigh add 10.1.0.33 lladdr 02:00:00:00:01:33 dev v0 nud stale router 2>/dev/null
ip neigh add fd01::20 lladdr 02:00:00:00:02:20 dev v0 nud permanent
ip neigh add fd01::21 lladdr 02:00:00:00:02:21 dev v0 nud stale router
ip neigh add proxy 10.1.0.99 dev v0
ip neigh add 10.1.0.40 lladdr 02:00:00:00:01:40 dev v1 nud permanent
bb ip neigh flush to 10.9.0.0/16; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ip -6 neigh flush dev
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
for i in 1 2 3 4 5 6; do ip neigh add 10.1.0.1$i lladdr 02:00:00:00:01:0$i dev v0 nud permanent; done
ip neigh add 10.1.0.30 lladdr 02:00:00:00:01:30 dev v0 nud stale
ip neigh add 10.1.0.31 lladdr 02:00:00:00:01:31 dev v0 nud reachable
ip neigh add 10.1.0.32 lladdr 02:00:00:00:01:32 dev v0 nud noarp
ip neigh add 10.1.0.33 lladdr 02:00:00:00:01:33 dev v0 nud stale router 2>/dev/null
ip neigh add fd01::20 lladdr 02:00:00:00:02:20 dev v0 nud permanent
ip neigh add fd01::21 lladdr 02:00:00:00:02:21 dev v0 nud stale router
ip neigh add proxy 10.1.0.99 dev v0
ip neigh add 10.1.0.40 lladdr 02:00:00:00:01:40 dev v1 nud permanent
bb ip -6 neigh flush dev v0; echo rc=$?
bb ip -6 neigh | sort
EOF_INNER
unshare -rn bash t_inner.sh
## ip neigh flush many
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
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
for i in 1 2 3 4 5 6; do ip neigh add 10.1.0.1$i lladdr 02:00:00:00:01:0$i dev v0 nud permanent; done
ip neigh add 10.1.0.30 lladdr 02:00:00:00:01:30 dev v0 nud stale
ip neigh add 10.1.0.31 lladdr 02:00:00:00:01:31 dev v0 nud reachable
ip neigh add 10.1.0.32 lladdr 02:00:00:00:01:32 dev v0 nud noarp
ip neigh add 10.1.0.33 lladdr 02:00:00:00:01:33 dev v0 nud stale router 2>/dev/null
ip neigh add fd01::20 lladdr 02:00:00:00:02:20 dev v0 nud permanent
ip neigh add fd01::21 lladdr 02:00:00:00:02:21 dev v0 nud stale router
ip neigh add proxy 10.1.0.99 dev v0
ip neigh add 10.1.0.40 lladdr 02:00:00:00:01:40 dev v1 nud permanent
for i in $(seq 1 200); do ip neigh add 10.1.1.$i lladdr 02:00:00:00:03:01 dev v0 nud stale; done
bb ip neigh flush dev v0 | tail -3; echo rc=${PIPESTATUS[0]}
bb ip neigh show dev v0 | wc -l
EOF_INNER
unshare -rn bash t_inner.sh
