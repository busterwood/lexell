## ifup no arguments
bb ifup
## ifdown no arguments
bb ifdown
## ifup --help
bb ifup --help
## ifdown --help
bb ifdown --help
## ifup -a with an interface
bb ifup -a eth0
## ifup bad option
bb ifup -x eth0
## ifup missing config
bb ifup -i nope eth0
## ifup default config missing
bb ifup eth0
## ifdown missing config
bb ifdown -i nope -a
## ifup -n inet static
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
mkdir -p stub
printf '#!/bin/sh\necho "run-parts $*"\n' > stub/run-parts
for c in udhcpc pon poff bootpc start-stop-daemon; do printf '#!/bin/sh\necho "%s $*"\n' $c > stub/$c; done
chmod +x stub/*
export PATH=$PWD/stub:$BB_LINKS:$PATH
export SHELL=/bin/sh
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link add d1 address 02:00:00:00:00:04 type dummy
st() { echo "-- state:"; cat /var/run/ifstate 2>&1; }
cat > if <<'E'
iface d0 inet static
	address 10.1.0.1
	netmask 255.255.255.0
	gateway 10.1.0.254
E
bb ifup -n -i if d0; echo rc=$?; st
EOF_INNER
unshare -rnm bash t_inner.sh
## ifup -n inet static all options
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
mkdir -p stub
printf '#!/bin/sh\necho "run-parts $*"\n' > stub/run-parts
for c in udhcpc pon poff bootpc start-stop-daemon; do printf '#!/bin/sh\necho "%s $*"\n' $c > stub/$c; done
chmod +x stub/*
export PATH=$PWD/stub:$BB_LINKS:$PATH
export SHELL=/bin/sh
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link add d1 address 02:00:00:00:00:04 type dummy
st() { echo "-- state:"; cat /var/run/ifstate 2>&1; }
cat > if <<'E'
iface d0 inet static
	address 10.1.0.1/24
	broadcast 10.1.0.255
	pointopoint 10.1.0.9
	mtu 1400
	hwaddress ether 02:00:00:00:00:99
	gateway 10.1.0.254
	metric 7
E
bb ifup -n -i if d0; echo rc=$?
EOF_INNER
unshare -rnm bash t_inner.sh
## ifup -n netmask bits
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
mkdir -p stub
printf '#!/bin/sh\necho "run-parts $*"\n' > stub/run-parts
for c in udhcpc pon poff bootpc start-stop-daemon; do printf '#!/bin/sh\necho "%s $*"\n' $c > stub/$c; done
chmod +x stub/*
export PATH=$PWD/stub:$BB_LINKS:$PATH
export SHELL=/bin/sh
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link add d1 address 02:00:00:00:00:04 type dummy
st() { echo "-- state:"; cat /var/run/ifstate 2>&1; }
cat > if <<'E'
iface d0 inet static
	address 10.1.0.1
	netmask 20
E
bb ifup -n -i if d0; echo rc=$?
EOF_INNER
unshare -rnm bash t_inner.sh
## ifup -n netmask zero
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
mkdir -p stub
printf '#!/bin/sh\necho "run-parts $*"\n' > stub/run-parts
for c in udhcpc pon poff bootpc start-stop-daemon; do printf '#!/bin/sh\necho "%s $*"\n' $c > stub/$c; done
chmod +x stub/*
export PATH=$PWD/stub:$BB_LINKS:$PATH
export SHELL=/bin/sh
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link add d1 address 02:00:00:00:00:04 type dummy
st() { echo "-- state:"; cat /var/run/ifstate 2>&1; }
cat > if <<'E'
iface d0 inet static
	address 10.1.0.1
	netmask 0.0.0.0
E
bb ifup -n -i if d0; echo rc=$?
EOF_INNER
unshare -rnm bash t_inner.sh
## ifup -n netmask bad
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
mkdir -p stub
printf '#!/bin/sh\necho "run-parts $*"\n' > stub/run-parts
for c in udhcpc pon poff bootpc start-stop-daemon; do printf '#!/bin/sh\necho "%s $*"\n' $c > stub/$c; done
chmod +x stub/*
export PATH=$PWD/stub:$BB_LINKS:$PATH
export SHELL=/bin/sh
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link add d1 address 02:00:00:00:00:04 type dummy
st() { echo "-- state:"; cat /var/run/ifstate 2>&1; }
cat > if <<'E'
iface d0 inet static
	address 10.1.0.1
	netmask 255.0.255.0
E
bb ifup -n -i if d0; echo rc=$?
EOF_INNER
unshare -rnm bash t_inner.sh
## ifup -n netmask trailing space
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
mkdir -p stub
printf '#!/bin/sh\necho "run-parts $*"\n' > stub/run-parts
for c in udhcpc pon poff bootpc start-stop-daemon; do printf '#!/bin/sh\necho "%s $*"\n' $c > stub/$c; done
chmod +x stub/*
export PATH=$PWD/stub:$BB_LINKS:$PATH
export SHELL=/bin/sh
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link add d1 address 02:00:00:00:00:04 type dummy
st() { echo "-- state:"; cat /var/run/ifstate 2>&1; }
printf 'iface d0 inet static\n\taddress 10.1.0.1\n\tnetmask 24 \n' > if
bb ifup -n -i if d0; echo rc=$?
EOF_INNER
unshare -rnm bash t_inner.sh
## ifup -n static without address
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
mkdir -p stub
printf '#!/bin/sh\necho "run-parts $*"\n' > stub/run-parts
for c in udhcpc pon poff bootpc start-stop-daemon; do printf '#!/bin/sh\necho "%s $*"\n' $c > stub/$c; done
chmod +x stub/*
export PATH=$PWD/stub:$BB_LINKS:$PATH
export SHELL=/bin/sh
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link add d1 address 02:00:00:00:00:04 type dummy
st() { echo "-- state:"; cat /var/run/ifstate 2>&1; }
cat > if <<'E'
iface d0 inet static
	netmask 255.255.255.0
E
bb ifup -n -i if d0; echo rc=$?
EOF_INNER
unshare -rnm bash t_inner.sh
## ifup -n inet6 static
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
mkdir -p stub
printf '#!/bin/sh\necho "run-parts $*"\n' > stub/run-parts
for c in udhcpc pon poff bootpc start-stop-daemon; do printf '#!/bin/sh\necho "%s $*"\n' $c > stub/$c; done
chmod +x stub/*
export PATH=$PWD/stub:$BB_LINKS:$PATH
export SHELL=/bin/sh
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link add d1 address 02:00:00:00:00:04 type dummy
st() { echo "-- state:"; cat /var/run/ifstate 2>&1; }
cat > if <<'E'
iface d0 inet6 static
	address fd01::1
	netmask 64
	gateway fd01::fe
	mtu 1280
E
bb ifup -n -i if d0; echo rc=$?
EOF_INNER
unshare -rnm bash t_inner.sh
## ifup -n inet6 static prefix in address
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
mkdir -p stub
printf '#!/bin/sh\necho "run-parts $*"\n' > stub/run-parts
for c in udhcpc pon poff bootpc start-stop-daemon; do printf '#!/bin/sh\necho "%s $*"\n' $c > stub/$c; done
chmod +x stub/*
export PATH=$PWD/stub:$BB_LINKS:$PATH
export SHELL=/bin/sh
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link add d1 address 02:00:00:00:00:04 type dummy
st() { echo "-- state:"; cat /var/run/ifstate 2>&1; }
cat > if <<'E'
iface d0 inet6 static
	address fd01::1/48
E
bb ifup -n -i if d0; echo rc=$?
EOF_INNER
unshare -rnm bash t_inner.sh
## ifup -n inet6 v4tunnel
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
mkdir -p stub
printf '#!/bin/sh\necho "run-parts $*"\n' > stub/run-parts
for c in udhcpc pon poff bootpc start-stop-daemon; do printf '#!/bin/sh\necho "%s $*"\n' $c > stub/$c; done
chmod +x stub/*
export PATH=$PWD/stub:$BB_LINKS:$PATH
export SHELL=/bin/sh
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link add d1 address 02:00:00:00:00:04 type dummy
st() { echo "-- state:"; cat /var/run/ifstate 2>&1; }
cat > if <<'E'
iface t6 inet6 v4tunnel
	address fd01::1
	netmask 64
	endpoint 10.9.0.1
	local 10.1.0.1
	ttl 64
	gateway fd01::fe
E
bb ifup -n -i if t6; echo rc=$?
EOF_INNER
unshare -rnm bash t_inner.sh
## ifup -n inet6 v4tunnel without endpoint
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
mkdir -p stub
printf '#!/bin/sh\necho "run-parts $*"\n' > stub/run-parts
for c in udhcpc pon poff bootpc start-stop-daemon; do printf '#!/bin/sh\necho "%s $*"\n' $c > stub/$c; done
chmod +x stub/*
export PATH=$PWD/stub:$BB_LINKS:$PATH
export SHELL=/bin/sh
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link add d1 address 02:00:00:00:00:04 type dummy
st() { echo "-- state:"; cat /var/run/ifstate 2>&1; }
cat > if <<'E'
iface t6 inet6 v4tunnel
	address fd01::1
	netmask 64
E
bb ifup -n -i if t6; echo rc=$?
EOF_INNER
unshare -rnm bash t_inner.sh
## ifup -n loopback
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
mkdir -p stub
printf '#!/bin/sh\necho "run-parts $*"\n' > stub/run-parts
for c in udhcpc pon poff bootpc start-stop-daemon; do printf '#!/bin/sh\necho "%s $*"\n' $c > stub/$c; done
chmod +x stub/*
export PATH=$PWD/stub:$BB_LINKS:$PATH
export SHELL=/bin/sh
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link add d1 address 02:00:00:00:00:04 type dummy
st() { echo "-- state:"; cat /var/run/ifstate 2>&1; }
cat > if <<'E'
iface lo inet loopback
iface lo inet6 loopback
E
bb ifup -n -i if lo; echo rc=$?
EOF_INNER
unshare -rnm bash t_inner.sh
## ifdown -n loopback
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
mkdir -p stub
printf '#!/bin/sh\necho "run-parts $*"\n' > stub/run-parts
for c in udhcpc pon poff bootpc start-stop-daemon; do printf '#!/bin/sh\necho "%s $*"\n' $c > stub/$c; done
chmod +x stub/*
export PATH=$PWD/stub:$BB_LINKS:$PATH
export SHELL=/bin/sh
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link add d1 address 02:00:00:00:00:04 type dummy
st() { echo "-- state:"; cat /var/run/ifstate 2>&1; }
cat > if <<'E'
iface lo inet loopback
iface lo inet6 loopback
E
bb ifdown -n -f -i if lo; echo rc=$?
EOF_INNER
unshare -rnm bash t_inner.sh
## ifup -n dhcp
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
mkdir -p stub
printf '#!/bin/sh\necho "run-parts $*"\n' > stub/run-parts
for c in udhcpc pon poff bootpc start-stop-daemon; do printf '#!/bin/sh\necho "%s $*"\n' $c > stub/$c; done
chmod +x stub/*
export PATH=$PWD/stub:$BB_LINKS:$PATH
export SHELL=/bin/sh
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link add d1 address 02:00:00:00:00:04 type dummy
st() { echo "-- state:"; cat /var/run/ifstate 2>&1; }
cat > if <<'E'
iface d0 inet dhcp
	hwaddress ether 02:00:00:00:00:99
	hostname box
	client 01:02
	script /x/y
	udhcpc_opts -t 3
E
bb ifup -n -i if d0; echo rc=$?
EOF_INNER
unshare -rnm bash t_inner.sh
## ifdown -n dhcp
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
mkdir -p stub
printf '#!/bin/sh\necho "run-parts $*"\n' > stub/run-parts
for c in udhcpc pon poff bootpc start-stop-daemon; do printf '#!/bin/sh\necho "%s $*"\n' $c > stub/$c; done
chmod +x stub/*
export PATH=$PWD/stub:$BB_LINKS:$PATH
export SHELL=/bin/sh
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link add d1 address 02:00:00:00:00:04 type dummy
st() { echo "-- state:"; cat /var/run/ifstate 2>&1; }
cat > if <<'E'
iface d0 inet dhcp
E
bb ifdown -n -f -i if d0; echo rc=$?
EOF_INNER
unshare -rnm bash t_inner.sh
## ifdown -n dhcp gone interface
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
mkdir -p stub
printf '#!/bin/sh\necho "run-parts $*"\n' > stub/run-parts
for c in udhcpc pon poff bootpc start-stop-daemon; do printf '#!/bin/sh\necho "%s $*"\n' $c > stub/$c; done
chmod +x stub/*
export PATH=$PWD/stub:$BB_LINKS:$PATH
export SHELL=/bin/sh
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link add d1 address 02:00:00:00:00:04 type dummy
st() { echo "-- state:"; cat /var/run/ifstate 2>&1; }
cat > if <<'E'
iface gone0 inet dhcp
E
bb ifdown -n -f -i if gone0; echo rc=$?
EOF_INNER
unshare -rnm bash t_inner.sh
## ifup -n bootp
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
mkdir -p stub
printf '#!/bin/sh\necho "run-parts $*"\n' > stub/run-parts
for c in udhcpc pon poff bootpc start-stop-daemon; do printf '#!/bin/sh\necho "%s $*"\n' $c > stub/$c; done
chmod +x stub/*
export PATH=$PWD/stub:$BB_LINKS:$PATH
export SHELL=/bin/sh
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link add d1 address 02:00:00:00:00:04 type dummy
st() { echo "-- state:"; cat /var/run/ifstate 2>&1; }
cat > if <<'E'
iface d0 inet bootp
	bootfile f
	server 10.0.0.1
	hwaddr 02:00:00:00:00:01
E
bb ifup -n -i if d0; echo rc=$?
bb ifdown -n -f -i if d0; echo rc=$?
EOF_INNER
unshare -rnm bash t_inner.sh
## ifup -n ppp
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
mkdir -p stub
printf '#!/bin/sh\necho "run-parts $*"\n' > stub/run-parts
for c in udhcpc pon poff bootpc start-stop-daemon; do printf '#!/bin/sh\necho "%s $*"\n' $c > stub/$c; done
chmod +x stub/*
export PATH=$PWD/stub:$BB_LINKS:$PATH
export SHELL=/bin/sh
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link add d1 address 02:00:00:00:00:04 type dummy
st() { echo "-- state:"; cat /var/run/ifstate 2>&1; }
cat > if <<'E'
iface ppp0 inet ppp
	provider isp
E
bb ifup -n -i if ppp0; echo rc=$?
bb ifdown -n -f -i if ppp0; echo rc=$?
EOF_INNER
unshare -rnm bash t_inner.sh
## ifup -n wvdial
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
mkdir -p stub
printf '#!/bin/sh\necho "run-parts $*"\n' > stub/run-parts
for c in udhcpc pon poff bootpc start-stop-daemon; do printf '#!/bin/sh\necho "%s $*"\n' $c > stub/$c; done
chmod +x stub/*
export PATH=$PWD/stub:$BB_LINKS:$PATH
export SHELL=/bin/sh
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link add d1 address 02:00:00:00:00:04 type dummy
st() { echo "-- state:"; cat /var/run/ifstate 2>&1; }
cat > if <<'E'
iface ppp0 inet wvdial
	provider isp
E
bb ifup -n -i if ppp0; echo rc=$?
bb ifdown -n -f -i if ppp0; echo rc=$?
EOF_INNER
unshare -rnm bash t_inner.sh
## ifup -n manual
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
mkdir -p stub
printf '#!/bin/sh\necho "run-parts $*"\n' > stub/run-parts
for c in udhcpc pon poff bootpc start-stop-daemon; do printf '#!/bin/sh\necho "%s $*"\n' $c > stub/$c; done
chmod +x stub/*
export PATH=$PWD/stub:$BB_LINKS:$PATH
export SHELL=/bin/sh
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link add d1 address 02:00:00:00:00:04 type dummy
st() { echo "-- state:"; cat /var/run/ifstate 2>&1; }
cat > if <<'E'
iface d0 inet manual
	up echo hello
	down echo bye
E
bb ifup -n -i if d0; echo rc=$?
bb ifdown -n -f -i if d0; echo rc=$?
EOF_INNER
unshare -rnm bash t_inner.sh
## ifup -n link none
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
mkdir -p stub
printf '#!/bin/sh\necho "run-parts $*"\n' > stub/run-parts
for c in udhcpc pon poff bootpc start-stop-daemon; do printf '#!/bin/sh\necho "%s $*"\n' $c > stub/$c; done
chmod +x stub/*
export PATH=$PWD/stub:$BB_LINKS:$PATH
export SHELL=/bin/sh
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link add d1 address 02:00:00:00:00:04 type dummy
st() { echo "-- state:"; cat /var/run/ifstate 2>&1; }
cat > if <<'E'
iface d0 link none
iface d0 inet6 manual
E
bb ifup -n -i if d0; echo rc=$?
EOF_INNER
unshare -rnm bash t_inner.sh
## ifup -n static down
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
mkdir -p stub
printf '#!/bin/sh\necho "run-parts $*"\n' > stub/run-parts
for c in udhcpc pon poff bootpc start-stop-daemon; do printf '#!/bin/sh\necho "%s $*"\n' $c > stub/$c; done
chmod +x stub/*
export PATH=$PWD/stub:$BB_LINKS:$PATH
export SHELL=/bin/sh
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link add d1 address 02:00:00:00:00:04 type dummy
st() { echo "-- state:"; cat /var/run/ifstate 2>&1; }
cat > if <<'E'
iface d0 inet static
	address 10.1.0.1/24
iface d0 inet6 static
	address fd01::1/64
E
bb ifdown -n -f -i if d0; echo rc=$?
EOF_INNER
unshare -rnm bash t_inner.sh
## ifdown -n static gone interface
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
mkdir -p stub
printf '#!/bin/sh\necho "run-parts $*"\n' > stub/run-parts
for c in udhcpc pon poff bootpc start-stop-daemon; do printf '#!/bin/sh\necho "%s $*"\n' $c > stub/$c; done
chmod +x stub/*
export PATH=$PWD/stub:$BB_LINKS:$PATH
export SHELL=/bin/sh
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link add d1 address 02:00:00:00:00:04 type dummy
st() { echo "-- state:"; cat /var/run/ifstate 2>&1; }
cat > if <<'E'
iface gone0 inet static
	address 10.1.0.1/24
iface gone0 inet6 static
	address fd01::1/64
E
bb ifdown -n -f -i if gone0; echo rc=$?
EOF_INNER
unshare -rnm bash t_inner.sh
## ifup static for real
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
mkdir -p stub
printf '#!/bin/sh\necho "run-parts $*"\n' > stub/run-parts
for c in udhcpc pon poff bootpc start-stop-daemon; do printf '#!/bin/sh\necho "%s $*"\n' $c > stub/$c; done
chmod +x stub/*
export PATH=$PWD/stub:$BB_LINKS:$PATH
export SHELL=/bin/sh
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link add d1 address 02:00:00:00:00:04 type dummy
st() { echo "-- state:"; cat /var/run/ifstate 2>&1; }
cat > if <<'E'
iface d0 inet static
	address 10.1.0.1/24
	gateway 10.1.0.254
	up echo up-cmd $IFACE
E
bb ifup -i if d0; echo rc=$?; st
ip -4 -o addr show dev d0 | cut -d' ' -f2-7
ip -4 route
EOF_INNER
unshare -rnm bash t_inner.sh
## ifup static verbose
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
mkdir -p stub
printf '#!/bin/sh\necho "run-parts $*"\n' > stub/run-parts
for c in udhcpc pon poff bootpc start-stop-daemon; do printf '#!/bin/sh\necho "%s $*"\n' $c > stub/$c; done
chmod +x stub/*
export PATH=$PWD/stub:$BB_LINKS:$PATH
export SHELL=/bin/sh
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link add d1 address 02:00:00:00:00:04 type dummy
st() { echo "-- state:"; cat /var/run/ifstate 2>&1; }
cat > if <<'E'
iface d0 inet static
	address 10.1.0.1/24
E
bb ifup -v -i if d0; echo rc=$?; st
EOF_INNER
unshare -rnm bash t_inner.sh
## ifdown static for real
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
mkdir -p stub
printf '#!/bin/sh\necho "run-parts $*"\n' > stub/run-parts
for c in udhcpc pon poff bootpc start-stop-daemon; do printf '#!/bin/sh\necho "%s $*"\n' $c > stub/$c; done
chmod +x stub/*
export PATH=$PWD/stub:$BB_LINKS:$PATH
export SHELL=/bin/sh
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link add d1 address 02:00:00:00:00:04 type dummy
st() { echo "-- state:"; cat /var/run/ifstate 2>&1; }
cat > if <<'E'
iface d0 inet static
	address 10.1.0.1/24
E
bb ifup -i if d0
bb ifdown -v -i if d0; echo rc=$?; st
ip -4 -o addr show dev d0
ip -o link show d0 | grep -o 'state [A-Z]*'
EOF_INNER
unshare -rnm bash t_inner.sh
## ifup already configured
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
mkdir -p stub
printf '#!/bin/sh\necho "run-parts $*"\n' > stub/run-parts
for c in udhcpc pon poff bootpc start-stop-daemon; do printf '#!/bin/sh\necho "%s $*"\n' $c > stub/$c; done
chmod +x stub/*
export PATH=$PWD/stub:$BB_LINKS:$PATH
export SHELL=/bin/sh
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link add d1 address 02:00:00:00:00:04 type dummy
st() { echo "-- state:"; cat /var/run/ifstate 2>&1; }
cat > if <<'E'
iface d0 inet manual
E
bb ifup -i if d0; echo rc=$?
bb ifup -i if d0; echo rc=$?; st
EOF_INNER
unshare -rnm bash t_inner.sh
## ifup -f when configured
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
mkdir -p stub
printf '#!/bin/sh\necho "run-parts $*"\n' > stub/run-parts
for c in udhcpc pon poff bootpc start-stop-daemon; do printf '#!/bin/sh\necho "%s $*"\n' $c > stub/$c; done
chmod +x stub/*
export PATH=$PWD/stub:$BB_LINKS:$PATH
export SHELL=/bin/sh
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link add d1 address 02:00:00:00:00:04 type dummy
st() { echo "-- state:"; cat /var/run/ifstate 2>&1; }
cat > if <<'E'
iface d0 inet manual
E
bb ifup -i if d0
bb ifup -f -i if d0; echo rc=$?; st
EOF_INNER
unshare -rnm bash t_inner.sh
## ifdown not configured
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
mkdir -p stub
printf '#!/bin/sh\necho "run-parts $*"\n' > stub/run-parts
for c in udhcpc pon poff bootpc start-stop-daemon; do printf '#!/bin/sh\necho "%s $*"\n' $c > stub/$c; done
chmod +x stub/*
export PATH=$PWD/stub:$BB_LINKS:$PATH
export SHELL=/bin/sh
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link add d1 address 02:00:00:00:00:04 type dummy
st() { echo "-- state:"; cat /var/run/ifstate 2>&1; }
cat > if <<'E'
iface d0 inet manual
E
bb ifdown -i if d0; echo rc=$?; st
EOF_INNER
unshare -rnm bash t_inner.sh
## ifdown -f not configured
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
mkdir -p stub
printf '#!/bin/sh\necho "run-parts $*"\n' > stub/run-parts
for c in udhcpc pon poff bootpc start-stop-daemon; do printf '#!/bin/sh\necho "%s $*"\n' $c > stub/$c; done
chmod +x stub/*
export PATH=$PWD/stub:$BB_LINKS:$PATH
export SHELL=/bin/sh
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link add d1 address 02:00:00:00:00:04 type dummy
st() { echo "-- state:"; cat /var/run/ifstate 2>&1; }
cat > if <<'E'
iface d0 inet manual
E
bb ifdown -f -i if d0; echo rc=$?; st
EOF_INNER
unshare -rnm bash t_inner.sh
## ifup unknown interface
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
mkdir -p stub
printf '#!/bin/sh\necho "run-parts $*"\n' > stub/run-parts
for c in udhcpc pon poff bootpc start-stop-daemon; do printf '#!/bin/sh\necho "%s $*"\n' $c > stub/$c; done
chmod +x stub/*
export PATH=$PWD/stub:$BB_LINKS:$PATH
export SHELL=/bin/sh
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link add d1 address 02:00:00:00:00:04 type dummy
st() { echo "-- state:"; cat /var/run/ifstate 2>&1; }
cat > if <<'E'
iface d0 inet manual
E
bb ifup -i if d9; echo rc=$?; st
EOF_INNER
unshare -rnm bash t_inner.sh
## ifup -f unknown interface
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
mkdir -p stub
printf '#!/bin/sh\necho "run-parts $*"\n' > stub/run-parts
for c in udhcpc pon poff bootpc start-stop-daemon; do printf '#!/bin/sh\necho "%s $*"\n' $c > stub/$c; done
chmod +x stub/*
export PATH=$PWD/stub:$BB_LINKS:$PATH
export SHELL=/bin/sh
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link add d1 address 02:00:00:00:00:04 type dummy
st() { echo "-- state:"; cat /var/run/ifstate 2>&1; }
cat > if <<'E'
iface d0 inet manual
E
bb ifup -f -i if d9; echo rc=$?; st
EOF_INNER
unshare -rnm bash t_inner.sh
## ifup -n unknown interface
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
mkdir -p stub
printf '#!/bin/sh\necho "run-parts $*"\n' > stub/run-parts
for c in udhcpc pon poff bootpc start-stop-daemon; do printf '#!/bin/sh\necho "%s $*"\n' $c > stub/$c; done
chmod +x stub/*
export PATH=$PWD/stub:$BB_LINKS:$PATH
export SHELL=/bin/sh
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link add d1 address 02:00:00:00:00:04 type dummy
st() { echo "-- state:"; cat /var/run/ifstate 2>&1; }
cat > if <<'E'
iface d0 inet manual
E
bb ifup -n -i if d9; echo rc=$?; st
EOF_INNER
unshare -rnm bash t_inner.sh
## ifup state file order
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
mkdir -p stub
printf '#!/bin/sh\necho "run-parts $*"\n' > stub/run-parts
for c in udhcpc pon poff bootpc start-stop-daemon; do printf '#!/bin/sh\necho "%s $*"\n' $c > stub/$c; done
chmod +x stub/*
export PATH=$PWD/stub:$BB_LINKS:$PATH
export SHELL=/bin/sh
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link add d1 address 02:00:00:00:00:04 type dummy
st() { echo "-- state:"; cat /var/run/ifstate 2>&1; }
cat > if <<'E'
iface d0 inet manual
iface d1 inet manual
iface d2 inet manual
E
bb ifup -i if d0; bb ifup -i if d1; st; bb ifup -i if d2; st
bb ifdown -i if d1; st
EOF_INNER
unshare -rnm bash t_inner.sh
## ifup logical name
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
mkdir -p stub
printf '#!/bin/sh\necho "run-parts $*"\n' > stub/run-parts
for c in udhcpc pon poff bootpc start-stop-daemon; do printf '#!/bin/sh\necho "%s $*"\n' $c > stub/$c; done
chmod +x stub/*
export PATH=$PWD/stub:$BB_LINKS:$PATH
export SHELL=/bin/sh
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link add d1 address 02:00:00:00:00:04 type dummy
st() { echo "-- state:"; cat /var/run/ifstate 2>&1; }
cat > if <<'E'
iface home inet manual
	up echo home up for $IFACE
E
bb ifup -i if d0=home; echo rc=$?; st
bb ifdown -i if d0=home; echo rc=$?; st
EOF_INNER
unshare -rnm bash t_inner.sh
## ifup -a
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
mkdir -p stub
printf '#!/bin/sh\necho "run-parts $*"\n' > stub/run-parts
for c in udhcpc pon poff bootpc start-stop-daemon; do printf '#!/bin/sh\necho "%s $*"\n' $c > stub/$c; done
chmod +x stub/*
export PATH=$PWD/stub:$BB_LINKS:$PATH
export SHELL=/bin/sh
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link add d1 address 02:00:00:00:00:04 type dummy
st() { echo "-- state:"; cat /var/run/ifstate 2>&1; }
cat > if <<'E'
auto d0 d1
auto lo
iface d0 inet manual
	up echo d0 up
iface d1 inet manual
	up echo d1 up
iface lo inet manual
	up echo lo up
E
bb ifup -a -i if; echo rc=$?; st
bb ifdown -a -i if; echo rc=$?; st
EOF_INNER
unshare -rnm bash t_inner.sh
## ifup -a nothing auto
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
mkdir -p stub
printf '#!/bin/sh\necho "run-parts $*"\n' > stub/run-parts
for c in udhcpc pon poff bootpc start-stop-daemon; do printf '#!/bin/sh\necho "%s $*"\n' $c > stub/$c; done
chmod +x stub/*
export PATH=$PWD/stub:$BB_LINKS:$PATH
export SHELL=/bin/sh
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link add d1 address 02:00:00:00:00:04 type dummy
st() { echo "-- state:"; cat /var/run/ifstate 2>&1; }
cat > if <<'E'
iface d0 inet manual
E
bb ifup -a -i if; echo rc=$?; st
EOF_INNER
unshare -rnm bash t_inner.sh
## ifup environment
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
mkdir -p stub
printf '#!/bin/sh\necho "run-parts $*"\n' > stub/run-parts
for c in udhcpc pon poff bootpc start-stop-daemon; do printf '#!/bin/sh\necho "%s $*"\n' $c > stub/$c; done
chmod +x stub/*
export PATH=$PWD/stub:$BB_LINKS:$PATH
export SHELL=/bin/sh
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link add d1 address 02:00:00:00:00:04 type dummy
st() { echo "-- state:"; cat /var/run/ifstate 2>&1; }
cat > if <<'E'
iface d0 inet manual
	my-opt some value
	Other.Opt x=y
	pre-up env | grep -E '^(IF_|IFACE|ADDRFAM|METHOD|MODE|PHASE)' | sort
	up env | grep -E '^(IF_|IFACE|ADDRFAM|METHOD|MODE|PHASE)' | sort
	down env | grep -E '^(IF_|IFACE|ADDRFAM|METHOD|MODE|PHASE)' | sort
	post-down env | grep -E '^(IF_|IFACE|ADDRFAM|METHOD|MODE|PHASE)' | sort
E
bb ifup -i if d0; echo rc=$?
bb ifdown -i if d0; echo rc=$?
EOF_INNER
unshare -rnm bash t_inner.sh
## ifup path passed
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
mkdir -p stub
printf '#!/bin/sh\necho "run-parts $*"\n' > stub/run-parts
for c in udhcpc pon poff bootpc start-stop-daemon; do printf '#!/bin/sh\necho "%s $*"\n' $c > stub/$c; done
chmod +x stub/*
export PATH=$PWD/stub:$BB_LINKS:$PATH
export SHELL=/bin/sh
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link add d1 address 02:00:00:00:00:04 type dummy
st() { echo "-- state:"; cat /var/run/ifstate 2>&1; }
cat > if <<'E'
iface d0 inet manual
	up test -n "$PATH" && echo has path
E
bb ifup -i if d0; echo rc=$?
EOF_INNER
unshare -rnm bash t_inner.sh
## ifup post-up and pre-down aliases
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
mkdir -p stub
printf '#!/bin/sh\necho "run-parts $*"\n' > stub/run-parts
for c in udhcpc pon poff bootpc start-stop-daemon; do printf '#!/bin/sh\necho "%s $*"\n' $c > stub/$c; done
chmod +x stub/*
export PATH=$PWD/stub:$BB_LINKS:$PATH
export SHELL=/bin/sh
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link add d1 address 02:00:00:00:00:04 type dummy
st() { echo "-- state:"; cat /var/run/ifstate 2>&1; }
cat > if <<'E'
iface d0 inet manual
	post-up echo one
	up echo two
	pre-down echo three
	down echo four
E
bb ifup -v -i if d0; echo rc=$?
bb ifdown -v -i if d0; echo rc=$?
EOF_INNER
unshare -rnm bash t_inner.sh
## ifup failing up command
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
mkdir -p stub
printf '#!/bin/sh\necho "run-parts $*"\n' > stub/run-parts
for c in udhcpc pon poff bootpc start-stop-daemon; do printf '#!/bin/sh\necho "%s $*"\n' $c > stub/$c; done
chmod +x stub/*
export PATH=$PWD/stub:$BB_LINKS:$PATH
export SHELL=/bin/sh
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link add d1 address 02:00:00:00:00:04 type dummy
st() { echo "-- state:"; cat /var/run/ifstate 2>&1; }
cat > if <<'E'
iface d0 inet manual
	up false
	up echo not reached
E
bb ifup -i if d0; echo rc=$?; st
EOF_INNER
unshare -rnm bash t_inner.sh
## ifup failing pre-up command
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
mkdir -p stub
printf '#!/bin/sh\necho "run-parts $*"\n' > stub/run-parts
for c in udhcpc pon poff bootpc start-stop-daemon; do printf '#!/bin/sh\necho "%s $*"\n' $c > stub/$c; done
chmod +x stub/*
export PATH=$PWD/stub:$BB_LINKS:$PATH
export SHELL=/bin/sh
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link add d1 address 02:00:00:00:00:04 type dummy
st() { echo "-- state:"; cat /var/run/ifstate 2>&1; }
cat > if <<'E'
iface d0 inet manual
	pre-up exit 3
E
bb ifup -i if d0; echo rc=$?; st
EOF_INNER
unshare -rnm bash t_inner.sh
## ifup failing method command
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
mkdir -p stub
printf '#!/bin/sh\necho "run-parts $*"\n' > stub/run-parts
for c in udhcpc pon poff bootpc start-stop-daemon; do printf '#!/bin/sh\necho "%s $*"\n' $c > stub/$c; done
chmod +x stub/*
export PATH=$PWD/stub:$BB_LINKS:$PATH
export SHELL=/bin/sh
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link add d1 address 02:00:00:00:00:04 type dummy
st() { echo "-- state:"; cat /var/run/ifstate 2>&1; }
cat > if <<'E'
iface d0 inet static
	address 10.1.0.1/40
E
bb ifup -i if d0; echo rc=$?; st
EOF_INNER
unshare -rnm bash t_inner.sh
## ifdown failing down command
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
mkdir -p stub
printf '#!/bin/sh\necho "run-parts $*"\n' > stub/run-parts
for c in udhcpc pon poff bootpc start-stop-daemon; do printf '#!/bin/sh\necho "%s $*"\n' $c > stub/$c; done
chmod +x stub/*
export PATH=$PWD/stub:$BB_LINKS:$PATH
export SHELL=/bin/sh
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link add d1 address 02:00:00:00:00:04 type dummy
st() { echo "-- state:"; cat /var/run/ifstate 2>&1; }
cat > if <<'E'
iface d0 inet manual
	down false
E
bb ifup -i if d0
bb ifdown -i if d0; echo rc=$?; st
EOF_INNER
unshare -rnm bash t_inner.sh
## ifup failing run-parts
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
mkdir -p stub
printf '#!/bin/sh\necho "run-parts $*"\n' > stub/run-parts
for c in udhcpc pon poff bootpc start-stop-daemon; do printf '#!/bin/sh\necho "%s $*"\n' $c > stub/$c; done
chmod +x stub/*
export PATH=$PWD/stub:$BB_LINKS:$PATH
export SHELL=/bin/sh
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link add d1 address 02:00:00:00:00:04 type dummy
st() { echo "-- state:"; cat /var/run/ifstate 2>&1; }
cat > if <<'E'
iface d0 inet manual
E
printf '#!/bin/sh\necho "run-parts $*"\nexit 1\n' > stub/run-parts
bb ifup -i if d0; echo rc=$?; st
EOF_INNER
unshare -rnm bash t_inner.sh
## ifup shell from SHELL
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
mkdir -p stub
printf '#!/bin/sh\necho "run-parts $*"\n' > stub/run-parts
for c in udhcpc pon poff bootpc start-stop-daemon; do printf '#!/bin/sh\necho "%s $*"\n' $c > stub/$c; done
chmod +x stub/*
export PATH=$PWD/stub:$BB_LINKS:$PATH
export SHELL=/bin/sh
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link add d1 address 02:00:00:00:00:04 type dummy
st() { echo "-- state:"; cat /var/run/ifstate 2>&1; }
cat > if <<'E'
iface d0 inet manual
	up echo via $0
E
SHELL=/bin/bash bb ifup -i if d0 | sed 's#.*/##'; echo rc=$?
EOF_INNER
unshare -rnm bash t_inner.sh
## ifup bad SHELL
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
mkdir -p stub
printf '#!/bin/sh\necho "run-parts $*"\n' > stub/run-parts
for c in udhcpc pon poff bootpc start-stop-daemon; do printf '#!/bin/sh\necho "%s $*"\n' $c > stub/$c; done
chmod +x stub/*
export PATH=$PWD/stub:$BB_LINKS:$PATH
export SHELL=/bin/sh
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link add d1 address 02:00:00:00:00:04 type dummy
st() { echo "-- state:"; cat /var/run/ifstate 2>&1; }
cat > if <<'E'
iface d0 inet manual
	up echo hi
E
SHELL=/nonexistent bb ifup -i if d0; echo rc=$?; st
EOF_INNER
unshare -rnm bash t_inner.sh
## ifup two definitions
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
mkdir -p stub
printf '#!/bin/sh\necho "run-parts $*"\n' > stub/run-parts
for c in udhcpc pon poff bootpc start-stop-daemon; do printf '#!/bin/sh\necho "%s $*"\n' $c > stub/$c; done
chmod +x stub/*
export PATH=$PWD/stub:$BB_LINKS:$PATH
export SHELL=/bin/sh
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link add d1 address 02:00:00:00:00:04 type dummy
st() { echo "-- state:"; cat /var/run/ifstate 2>&1; }
cat > if <<'E'
iface d0 inet manual
	up echo v4
iface d0 inet6 manual
	up echo v6
E
bb ifup -i if d0; echo rc=$?
EOF_INNER
unshare -rnm bash t_inner.sh
## ifup mapping
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
mkdir -p stub
printf '#!/bin/sh\necho "run-parts $*"\n' > stub/run-parts
for c in udhcpc pon poff bootpc start-stop-daemon; do printf '#!/bin/sh\necho "%s $*"\n' $c > stub/$c; done
chmod +x stub/*
export PATH=$PWD/stub:$BB_LINKS:$PATH
export SHELL=/bin/sh
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link add d1 address 02:00:00:00:00:04 type dummy
st() { echo "-- state:"; cat /var/run/ifstate 2>&1; }
cat > map.sh <<'E'
#!/bin/sh
echo "mapping $1" >&2
while read a; do echo "line $a" >&2; done
echo "work  "
E
chmod +x map.sh
cat > if <<'E'
mapping d*
	script ./map.sh
	map HOME
	map WORK
iface work inet manual
	up echo work up on $IFACE
E
bb ifup -i if d0; echo rc=$?; st
EOF_INNER
unshare -rnm bash t_inner.sh
## ifup -v mapping
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
mkdir -p stub
printf '#!/bin/sh\necho "run-parts $*"\n' > stub/run-parts
for c in udhcpc pon poff bootpc start-stop-daemon; do printf '#!/bin/sh\necho "%s $*"\n' $c > stub/$c; done
chmod +x stub/*
export PATH=$PWD/stub:$BB_LINKS:$PATH
export SHELL=/bin/sh
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link add d1 address 02:00:00:00:00:04 type dummy
st() { echo "-- state:"; cat /var/run/ifstate 2>&1; }
cat > map.sh <<'E'
#!/bin/sh
echo work
E
chmod +x map.sh
cat > if <<'E'
mapping x* d*
	script ./map.sh
iface work inet manual
E
bb ifup -v -i if d0; echo rc=$?; st
EOF_INNER
unshare -rnm bash t_inner.sh
## ifup -m skips mapping
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
mkdir -p stub
printf '#!/bin/sh\necho "run-parts $*"\n' > stub/run-parts
for c in udhcpc pon poff bootpc start-stop-daemon; do printf '#!/bin/sh\necho "%s $*"\n' $c > stub/$c; done
chmod +x stub/*
export PATH=$PWD/stub:$BB_LINKS:$PATH
export SHELL=/bin/sh
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link add d1 address 02:00:00:00:00:04 type dummy
st() { echo "-- state:"; cat /var/run/ifstate 2>&1; }
cat > map.sh <<'E'
#!/bin/sh
echo work
E
chmod +x map.sh
cat > if <<'E'
mapping d*
	script ./map.sh
iface work inet manual
iface d0 inet manual
	up echo plain d0
E
bb ifup -m -i if d0; echo rc=$?; st
EOF_INNER
unshare -rnm bash t_inner.sh
## ifup mapping script fails
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
mkdir -p stub
printf '#!/bin/sh\necho "run-parts $*"\n' > stub/run-parts
for c in udhcpc pon poff bootpc start-stop-daemon; do printf '#!/bin/sh\necho "%s $*"\n' $c > stub/$c; done
chmod +x stub/*
export PATH=$PWD/stub:$BB_LINKS:$PATH
export SHELL=/bin/sh
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link add d1 address 02:00:00:00:00:04 type dummy
st() { echo "-- state:"; cat /var/run/ifstate 2>&1; }
cat > map.sh <<'E'
#!/bin/sh
echo work
exit 1
E
chmod +x map.sh
cat > if <<'E'
mapping d*
	script ./map.sh
iface d0 inet manual
	up echo kept d0
E
bb ifup -i if d0; echo rc=$?; st
EOF_INNER
unshare -rnm bash t_inner.sh
## ifup mapping script prints nothing
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
mkdir -p stub
printf '#!/bin/sh\necho "run-parts $*"\n' > stub/run-parts
for c in udhcpc pon poff bootpc start-stop-daemon; do printf '#!/bin/sh\necho "%s $*"\n' $c > stub/$c; done
chmod +x stub/*
export PATH=$PWD/stub:$BB_LINKS:$PATH
export SHELL=/bin/sh
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link add d1 address 02:00:00:00:00:04 type dummy
st() { echo "-- state:"; cat /var/run/ifstate 2>&1; }
printf '#!/bin/sh\n' > map.sh; chmod +x map.sh
cat > if <<'E'
mapping d*
	script ./map.sh
iface d0 inet manual
E
bb ifup -i if d0; echo rc=$?
EOF_INNER
unshare -rnm bash t_inner.sh
## ifup mapping script missing
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
mkdir -p stub
printf '#!/bin/sh\necho "run-parts $*"\n' > stub/run-parts
for c in udhcpc pon poff bootpc start-stop-daemon; do printf '#!/bin/sh\necho "%s $*"\n' $c > stub/$c; done
chmod +x stub/*
export PATH=$PWD/stub:$BB_LINKS:$PATH
export SHELL=/bin/sh
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link add d1 address 02:00:00:00:00:04 type dummy
st() { echo "-- state:"; cat /var/run/ifstate 2>&1; }
cat > if <<'E'
mapping d*
	script ./nosuch.sh
iface d0 inet manual
E
bb ifup -i if d0; echo rc=$?
EOF_INNER
unshare -rnm bash t_inner.sh
## ifup two mappings chain
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
mkdir -p stub
printf '#!/bin/sh\necho "run-parts $*"\n' > stub/run-parts
for c in udhcpc pon poff bootpc start-stop-daemon; do printf '#!/bin/sh\necho "%s $*"\n' $c > stub/$c; done
chmod +x stub/*
export PATH=$PWD/stub:$BB_LINKS:$PATH
export SHELL=/bin/sh
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link add d1 address 02:00:00:00:00:04 type dummy
st() { echo "-- state:"; cat /var/run/ifstate 2>&1; }
printf '#!/bin/sh\necho mid\n' > m1.sh; printf '#!/bin/sh\necho "end-$1"\n' > m2.sh; chmod +x m1.sh m2.sh
cat > if <<'E'
mapping d0
	script ./m1.sh
mapping mid
	script ./m2.sh
iface end-d0 inet manual
	up echo chained
E
bb ifup -v -i if d0; echo rc=$?; st
EOF_INNER
unshare -rnm bash t_inner.sh
## ifdown does not map
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
mkdir -p stub
printf '#!/bin/sh\necho "run-parts $*"\n' > stub/run-parts
for c in udhcpc pon poff bootpc start-stop-daemon; do printf '#!/bin/sh\necho "%s $*"\n' $c > stub/$c; done
chmod +x stub/*
export PATH=$PWD/stub:$BB_LINKS:$PATH
export SHELL=/bin/sh
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link add d1 address 02:00:00:00:00:04 type dummy
st() { echo "-- state:"; cat /var/run/ifstate 2>&1; }
printf '#!/bin/sh\necho work\n' > map.sh; chmod +x map.sh
cat > if <<'E'
mapping d*
	script ./map.sh
iface work inet manual
E
bb ifup -i if d0
bb ifdown -i if d0; echo rc=$?; st
EOF_INNER
unshare -rnm bash t_inner.sh
## ifup comments and blank lines
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
mkdir -p stub
printf '#!/bin/sh\necho "run-parts $*"\n' > stub/run-parts
for c in udhcpc pon poff bootpc start-stop-daemon; do printf '#!/bin/sh\necho "%s $*"\n' $c > stub/$c; done
chmod +x stub/*
export PATH=$PWD/stub:$BB_LINKS:$PATH
export SHELL=/bin/sh
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link add d1 address 02:00:00:00:00:04 type dummy
st() { echo "-- state:"; cat /var/run/ifstate 2>&1; }
cat > if <<'E'
# comment

   # indented comment
iface d0 inet manual
	# option comment
	up echo ok
E
bb ifup -i if d0; echo rc=$?
EOF_INNER
unshare -rnm bash t_inner.sh
## ifup continuation lines
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
mkdir -p stub
printf '#!/bin/sh\necho "run-parts $*"\n' > stub/run-parts
for c in udhcpc pon poff bootpc start-stop-daemon; do printf '#!/bin/sh\necho "%s $*"\n' $c > stub/$c; done
chmod +x stub/*
export PATH=$PWD/stub:$BB_LINKS:$PATH
export SHELL=/bin/sh
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link add d1 address 02:00:00:00:00:04 type dummy
st() { echo "-- state:"; cat /var/run/ifstate 2>&1; }
printf 'iface d0 \\\ninet manual\n\tup echo one \\\ntwo\n' > if
bb ifup -i if d0; echo rc=$?
EOF_INNER
unshare -rnm bash t_inner.sh
## ifup continuation at end of file
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
mkdir -p stub
printf '#!/bin/sh\necho "run-parts $*"\n' > stub/run-parts
for c in udhcpc pon poff bootpc start-stop-daemon; do printf '#!/bin/sh\necho "%s $*"\n' $c > stub/$c; done
chmod +x stub/*
export PATH=$PWD/stub:$BB_LINKS:$PATH
export SHELL=/bin/sh
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link add d1 address 02:00:00:00:00:04 type dummy
st() { echo "-- state:"; cat /var/run/ifstate 2>&1; }
printf 'iface d0 inet manual\n\tup echo x \\' > if
bb ifup -i if d0; echo rc=$?
EOF_INNER
unshare -rnm bash t_inner.sh
## ifup source
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
mkdir -p stub
printf '#!/bin/sh\necho "run-parts $*"\n' > stub/run-parts
for c in udhcpc pon poff bootpc start-stop-daemon; do printf '#!/bin/sh\necho "%s $*"\n' $c > stub/$c; done
chmod +x stub/*
export PATH=$PWD/stub:$BB_LINKS:$PATH
export SHELL=/bin/sh
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link add d1 address 02:00:00:00:00:04 type dummy
st() { echo "-- state:"; cat /var/run/ifstate 2>&1; }
cat > if2 <<'E'
iface d0 inet manual
	up echo from source
E
printf 'source if2\n' > if
bb ifup -i if d0; echo rc=$?
EOF_INNER
unshare -rnm bash t_inner.sh
## ifup source-directory
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
mkdir -p stub
printf '#!/bin/sh\necho "run-parts $*"\n' > stub/run-parts
for c in udhcpc pon poff bootpc start-stop-daemon; do printf '#!/bin/sh\necho "%s $*"\n' $c > stub/$c; done
chmod +x stub/*
export PATH=$PWD/stub:$BB_LINKS:$PATH
export SHELL=/bin/sh
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link add d1 address 02:00:00:00:00:04 type dummy
st() { echo "-- state:"; cat /var/run/ifstate 2>&1; }
mkdir ifd; cat > ifd/a <<'E'
iface d0 inet manual
	up echo from dir
E
printf 'hidden\n' > ifd/.hidden
printf 'source-directory ifd\n' > if
bb ifup -i if d0; echo rc=$?
EOF_INNER
unshare -rnm bash t_inner.sh
## ifup source-dir missing
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
mkdir -p stub
printf '#!/bin/sh\necho "run-parts $*"\n' > stub/run-parts
for c in udhcpc pon poff bootpc start-stop-daemon; do printf '#!/bin/sh\necho "%s $*"\n' $c > stub/$c; done
chmod +x stub/*
export PATH=$PWD/stub:$BB_LINKS:$PATH
export SHELL=/bin/sh
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link add d1 address 02:00:00:00:00:04 type dummy
st() { echo "-- state:"; cat /var/run/ifstate 2>&1; }
printf 'source-dir nodir\n' > if
bb ifup -i if d0; echo rc=$?
EOF_INNER
unshare -rnm bash t_inner.sh
## ifup source missing file
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
mkdir -p stub
printf '#!/bin/sh\necho "run-parts $*"\n' > stub/run-parts
for c in udhcpc pon poff bootpc start-stop-daemon; do printf '#!/bin/sh\necho "%s $*"\n' $c > stub/$c; done
chmod +x stub/*
export PATH=$PWD/stub:$BB_LINKS:$PATH
export SHELL=/bin/sh
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link add d1 address 02:00:00:00:00:04 type dummy
st() { echo "-- state:"; cat /var/run/ifstate 2>&1; }
printf 'source nofile\n' > if
bb ifup -i if d0; echo rc=$?
EOF_INNER
unshare -rnm bash t_inner.sh
## ifup too few parameters
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
mkdir -p stub
printf '#!/bin/sh\necho "run-parts $*"\n' > stub/run-parts
for c in udhcpc pon poff bootpc start-stop-daemon; do printf '#!/bin/sh\necho "%s $*"\n' $c > stub/$c; done
chmod +x stub/*
export PATH=$PWD/stub:$BB_LINKS:$PATH
export SHELL=/bin/sh
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link add d1 address 02:00:00:00:00:04 type dummy
st() { echo "-- state:"; cat /var/run/ifstate 2>&1; }
printf '  iface d0 inet\n' > if
bb ifup -i if d0; echo rc=$?
EOF_INNER
unshare -rnm bash t_inner.sh
## ifup too many parameters
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
mkdir -p stub
printf '#!/bin/sh\necho "run-parts $*"\n' > stub/run-parts
for c in udhcpc pon poff bootpc start-stop-daemon; do printf '#!/bin/sh\necho "%s $*"\n' $c > stub/$c; done
chmod +x stub/*
export PATH=$PWD/stub:$BB_LINKS:$PATH
export SHELL=/bin/sh
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link add d1 address 02:00:00:00:00:04 type dummy
st() { echo "-- state:"; cat /var/run/ifstate 2>&1; }
printf 'iface d0 inet manual extra\n' > if
bb ifup -i if d0; echo rc=$?
EOF_INNER
unshare -rnm bash t_inner.sh
## ifup trailing whitespace on iface line
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
mkdir -p stub
printf '#!/bin/sh\necho "run-parts $*"\n' > stub/run-parts
for c in udhcpc pon poff bootpc start-stop-daemon; do printf '#!/bin/sh\necho "%s $*"\n' $c > stub/$c; done
chmod +x stub/*
export PATH=$PWD/stub:$BB_LINKS:$PATH
export SHELL=/bin/sh
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link add d1 address 02:00:00:00:00:04 type dummy
st() { echo "-- state:"; cat /var/run/ifstate 2>&1; }
printf 'iface d0 inet manual  \t\n\tup echo ok\n' > if
bb ifup -i if d0; echo rc=$?
EOF_INNER
unshare -rnm bash t_inner.sh
## ifup unknown address type
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
mkdir -p stub
printf '#!/bin/sh\necho "run-parts $*"\n' > stub/run-parts
for c in udhcpc pon poff bootpc start-stop-daemon; do printf '#!/bin/sh\necho "%s $*"\n' $c > stub/$c; done
chmod +x stub/*
export PATH=$PWD/stub:$BB_LINKS:$PATH
export SHELL=/bin/sh
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link add d1 address 02:00:00:00:00:04 type dummy
st() { echo "-- state:"; cat /var/run/ifstate 2>&1; }
printf 'iface d0 ipx manual\n' > if
bb ifup -i if d0; echo rc=$?
EOF_INNER
unshare -rnm bash t_inner.sh
## ifup unknown method
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
mkdir -p stub
printf '#!/bin/sh\necho "run-parts $*"\n' > stub/run-parts
for c in udhcpc pon poff bootpc start-stop-daemon; do printf '#!/bin/sh\necho "%s $*"\n' $c > stub/$c; done
chmod +x stub/*
export PATH=$PWD/stub:$BB_LINKS:$PATH
export SHELL=/bin/sh
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link add d1 address 02:00:00:00:00:04 type dummy
st() { echo "-- state:"; cat /var/run/ifstate 2>&1; }
printf 'iface d0 inet magic\n' > if
bb ifup -i if d0; echo rc=$?
EOF_INNER
unshare -rnm bash t_inner.sh
## ifup method of another family
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
mkdir -p stub
printf '#!/bin/sh\necho "run-parts $*"\n' > stub/run-parts
for c in udhcpc pon poff bootpc start-stop-daemon; do printf '#!/bin/sh\necho "%s $*"\n' $c > stub/$c; done
chmod +x stub/*
export PATH=$PWD/stub:$BB_LINKS:$PATH
export SHELL=/bin/sh
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link add d1 address 02:00:00:00:00:04 type dummy
st() { echo "-- state:"; cat /var/run/ifstate 2>&1; }
printf 'iface d0 inet6 dhcp\n' > if
bb ifup -i if d0; echo rc=$?
EOF_INNER
unshare -rnm bash t_inner.sh
## ifup option with empty value
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
mkdir -p stub
printf '#!/bin/sh\necho "run-parts $*"\n' > stub/run-parts
for c in udhcpc pon poff bootpc start-stop-daemon; do printf '#!/bin/sh\necho "%s $*"\n' $c > stub/$c; done
chmod +x stub/*
export PATH=$PWD/stub:$BB_LINKS:$PATH
export SHELL=/bin/sh
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link add d1 address 02:00:00:00:00:04 type dummy
st() { echo "-- state:"; cat /var/run/ifstate 2>&1; }
printf 'iface d0 inet manual\n\taddress\n' > if
bb ifup -i if d0; echo rc=$?
EOF_INNER
unshare -rnm bash t_inner.sh
## ifup duplicate option
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
mkdir -p stub
printf '#!/bin/sh\necho "run-parts $*"\n' > stub/run-parts
for c in udhcpc pon poff bootpc start-stop-daemon; do printf '#!/bin/sh\necho "%s $*"\n' $c > stub/$c; done
chmod +x stub/*
export PATH=$PWD/stub:$BB_LINKS:$PATH
export SHELL=/bin/sh
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link add d1 address 02:00:00:00:00:04 type dummy
st() { echo "-- state:"; cat /var/run/ifstate 2>&1; }
printf 'iface d0 inet static\n\taddress 1.2.3.4\n\taddress 1.2.3.5\n' > if
bb ifup -i if d0; echo rc=$?
EOF_INNER
unshare -rnm bash t_inner.sh
## ifup duplicate bnmask
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
mkdir -p stub
printf '#!/bin/sh\necho "run-parts $*"\n' > stub/run-parts
for c in udhcpc pon poff bootpc start-stop-daemon; do printf '#!/bin/sh\necho "%s $*"\n' $c > stub/$c; done
chmod +x stub/*
export PATH=$PWD/stub:$BB_LINKS:$PATH
export SHELL=/bin/sh
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link add d1 address 02:00:00:00:00:04 type dummy
st() { echo "-- state:"; cat /var/run/ifstate 2>&1; }
printf 'iface d0 inet static\n\taddress 1.2.3.4/8\n\tbnmask 9\n' > if
bb ifup -n -i if d0; echo rc=$?
EOF_INNER
unshare -rnm bash t_inner.sh
## ifup duplicate up allowed
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
mkdir -p stub
printf '#!/bin/sh\necho "run-parts $*"\n' > stub/run-parts
for c in udhcpc pon poff bootpc start-stop-daemon; do printf '#!/bin/sh\necho "%s $*"\n' $c > stub/$c; done
chmod +x stub/*
export PATH=$PWD/stub:$BB_LINKS:$PATH
export SHELL=/bin/sh
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link add d1 address 02:00:00:00:00:04 type dummy
st() { echo "-- state:"; cat /var/run/ifstate 2>&1; }
printf 'iface d0 inet manual\n\tup echo a\n\tup echo b\n\tpost-up echo c\n' > if
bb ifup -i if d0; echo rc=$?
EOF_INNER
unshare -rnm bash t_inner.sh
## ifup misplaced option
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
mkdir -p stub
printf '#!/bin/sh\necho "run-parts $*"\n' > stub/run-parts
for c in udhcpc pon poff bootpc start-stop-daemon; do printf '#!/bin/sh\necho "%s $*"\n' $c > stub/$c; done
chmod +x stub/*
export PATH=$PWD/stub:$BB_LINKS:$PATH
export SHELL=/bin/sh
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link add d1 address 02:00:00:00:00:04 type dummy
st() { echo "-- state:"; cat /var/run/ifstate 2>&1; }
printf 'address 1.2.3.4\niface d0 inet manual\n' > if
bb ifup -i if d0; echo rc=$?
EOF_INNER
unshare -rnm bash t_inner.sh
## ifup misplaced option after auto
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
mkdir -p stub
printf '#!/bin/sh\necho "run-parts $*"\n' > stub/run-parts
for c in udhcpc pon poff bootpc start-stop-daemon; do printf '#!/bin/sh\necho "%s $*"\n' $c > stub/$c; done
chmod +x stub/*
export PATH=$PWD/stub:$BB_LINKS:$PATH
export SHELL=/bin/sh
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link add d1 address 02:00:00:00:00:04 type dummy
st() { echo "-- state:"; cat /var/run/ifstate 2>&1; }
printf 'iface d0 inet manual\nauto d0\n\tup echo x\n' > if
bb ifup -i if d0; echo rc=$?
EOF_INNER
unshare -rnm bash t_inner.sh
## ifup misplaced mapping option
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
mkdir -p stub
printf '#!/bin/sh\necho "run-parts $*"\n' > stub/run-parts
for c in udhcpc pon poff bootpc start-stop-daemon; do printf '#!/bin/sh\necho "%s $*"\n' $c > stub/$c; done
chmod +x stub/*
export PATH=$PWD/stub:$BB_LINKS:$PATH
export SHELL=/bin/sh
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link add d1 address 02:00:00:00:00:04 type dummy
st() { echo "-- state:"; cat /var/run/ifstate 2>&1; }
printf 'mapping d*\n\tfoo bar\n' > if
bb ifup -i if d0; echo rc=$?
EOF_INNER
unshare -rnm bash t_inner.sh
## ifup duplicate mapping script
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
mkdir -p stub
printf '#!/bin/sh\necho "run-parts $*"\n' > stub/run-parts
for c in udhcpc pon poff bootpc start-stop-daemon; do printf '#!/bin/sh\necho "%s $*"\n' $c > stub/$c; done
chmod +x stub/*
export PATH=$PWD/stub:$BB_LINKS:$PATH
export SHELL=/bin/sh
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link add d1 address 02:00:00:00:00:04 type dummy
st() { echo "-- state:"; cat /var/run/ifstate 2>&1; }
printf 'mapping d*\n\tscript a\n\tscript b\n' > if
bb ifup -i if d0; echo rc=$?
EOF_INNER
unshare -rnm bash t_inner.sh
## ifup auto twice
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
mkdir -p stub
printf '#!/bin/sh\necho "run-parts $*"\n' > stub/run-parts
for c in udhcpc pon poff bootpc start-stop-daemon; do printf '#!/bin/sh\necho "%s $*"\n' $c > stub/$c; done
chmod +x stub/*
export PATH=$PWD/stub:$BB_LINKS:$PATH
export SHELL=/bin/sh
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link add d1 address 02:00:00:00:00:04 type dummy
st() { echo "-- state:"; cat /var/run/ifstate 2>&1; }
printf 'auto d0\nauto d1 d0\niface d0 inet manual\n' > if
bb ifup -i if d0 2>&1 | sed 's/: [A-Z].*$/: ERRNO/'; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rnm bash t_inner.sh
## ifup hwaddress without class
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
mkdir -p stub
printf '#!/bin/sh\necho "run-parts $*"\n' > stub/run-parts
for c in udhcpc pon poff bootpc start-stop-daemon; do printf '#!/bin/sh\necho "%s $*"\n' $c > stub/$c; done
chmod +x stub/*
export PATH=$PWD/stub:$BB_LINKS:$PATH
export SHELL=/bin/sh
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link add d1 address 02:00:00:00:00:04 type dummy
st() { echo "-- state:"; cat /var/run/ifstate 2>&1; }
cat > if <<'E'
iface d0 inet static
	address 10.1.0.1/24
	hwaddress 02:00:00:00:00:99
E
bb ifup -n -i if d0; echo rc=$?
EOF_INNER
unshare -rnm bash t_inner.sh
## ifup option with tabs in value
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
mkdir -p stub
printf '#!/bin/sh\necho "run-parts $*"\n' > stub/run-parts
for c in udhcpc pon poff bootpc start-stop-daemon; do printf '#!/bin/sh\necho "%s $*"\n' $c > stub/$c; done
chmod +x stub/*
export PATH=$PWD/stub:$BB_LINKS:$PATH
export SHELL=/bin/sh
ip link add d0 address 02:00:00:00:00:03 type dummy
ip link add d1 address 02:00:00:00:00:04 type dummy
st() { echo "-- state:"; cat /var/run/ifstate 2>&1; }
printf 'iface d0 inet manual\n\tup\techo\ttabbed\n' > if
bb ifup -i if d0; echo rc=$?
EOF_INNER
unshare -rnm bash t_inner.sh
