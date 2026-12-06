## ifplugd --help
bb ifplugd --help
## ifplugd bad option
bb ifplugd -X
## ifplugd unknown API mode
bb ifplugd -n -s -m z
## ifplugd bad poll time
bb ifplugd -n -s -t x
## ifplugd negative delay
bb ifplugd -n -s -u -1
## ifplugd -k without daemon
bb ifplugd -k -i nosuch0; echo rc=$?
## ifplugd missing interface [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
cat > act.sh <<'E'
#!/bin/sh
echo "act: $* prev=$IFPLUGD_PREVIOUS cur=$IFPLUGD_CURRENT" >> "${0%/*}/act.log"
exit ${ACT_RC:-0}
E
chmod +x act.sh
: > act.log
# waitlog FILE PATTERN: up to 10 s
waitlog() { for i in $(seq 200); do grep -q -- "$2" "$1" 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $2 in $1"; return 1; }
waitgone() { for i in $(seq 200); do kill -0 $1 2>/dev/null || return 0; sleep 0.05; done; echo "TIMEOUT waiting for exit"; return 1; }
nb() { sed 's/started: BusyBox .*/started: BANNER/'; }
trap 'rm -f err' EXIT
bb ifplugd -n -s -i nope 2>&1 | nb; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rnm bash t_inner.sh
## ifplugd link up at start then TERM [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
cat > act.sh <<'E'
#!/bin/sh
echo "act: $* prev=$IFPLUGD_PREVIOUS cur=$IFPLUGD_CURRENT" >> "${0%/*}/act.log"
exit ${ACT_RC:-0}
E
chmod +x act.sh
: > act.log
# waitlog FILE PATTERN: up to 10 s
waitlog() { for i in $(seq 200); do grep -q -- "$2" "$1" 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $2 in $1"; return 1; }
waitgone() { for i in $(seq 200); do kill -0 $1 2>/dev/null || return 0; sleep 0.05; done; echo "TIMEOUT waiting for exit"; return 1; }
nb() { sed 's/started: BusyBox .*/started: BANNER/'; }
trap 'rm -f err' EXIT
ip link set v1 up; ip link set v0 up
bb ifplugd -n -s -i v0 -r ./act.sh -u 0 -d 0 2>err & P=$!
waitlog act.log "v0 up"
waitlog err "exit code"
kill -TERM $P; wait $P; echo rc=$?
nb < err; cat act.log
EOF_INNER
unshare -rnm bash t_inner.sh
## ifplugd upping interface [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
cat > act.sh <<'E'
#!/bin/sh
echo "act: $* prev=$IFPLUGD_PREVIOUS cur=$IFPLUGD_CURRENT" >> "${0%/*}/act.log"
exit ${ACT_RC:-0}
E
chmod +x act.sh
: > act.log
# waitlog FILE PATTERN: up to 10 s
waitlog() { for i in $(seq 200); do grep -q -- "$2" "$1" 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $2 in $1"; return 1; }
waitgone() { for i in $(seq 200); do kill -0 $1 2>/dev/null || return 0; sleep 0.05; done; echo "TIMEOUT waiting for exit"; return 1; }
nb() { sed 's/started: BusyBox .*/started: BANNER/'; }
trap 'rm -f err' EXIT
ip link set v1 up
bb ifplugd -n -s -i v0 -r ./act.sh -u 0 -d 0 2>err & P=$!
waitlog err "exit code"
kill -INT $P; wait $P; echo rc=$?
nb < err; cat act.log
ip -o link show v0 | grep -o '<[A-Z,_]*>'
EOF_INNER
unshare -rnm bash t_inner.sh
## ifplugd -a no auto up [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
cat > act.sh <<'E'
#!/bin/sh
echo "act: $* prev=$IFPLUGD_PREVIOUS cur=$IFPLUGD_CURRENT" >> "${0%/*}/act.log"
exit ${ACT_RC:-0}
E
chmod +x act.sh
: > act.log
# waitlog FILE PATTERN: up to 10 s
waitlog() { for i in $(seq 200); do grep -q -- "$2" "$1" 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $2 in $1"; return 1; }
waitgone() { for i in $(seq 200); do kill -0 $1 2>/dev/null || return 0; sleep 0.05; done; echo "TIMEOUT waiting for exit"; return 1; }
nb() { sed 's/started: BusyBox .*/started: BANNER/'; }
trap 'rm -f err' EXIT
ip link set v1 up
bb ifplugd -n -s -a -i v0 -r ./act.sh -u 0 -d 0 2>err & P=$!
waitlog err "link is"
kill -TERM $P; wait $P; echo rc=$?
nb < err; cat act.log
EOF_INNER
unshare -rnm bash t_inner.sh
## ifplugd link changes [timeout=30]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
cat > act.sh <<'E'
#!/bin/sh
echo "act: $* prev=$IFPLUGD_PREVIOUS cur=$IFPLUGD_CURRENT" >> "${0%/*}/act.log"
exit ${ACT_RC:-0}
E
chmod +x act.sh
: > act.log
# waitlog FILE PATTERN: up to 10 s
waitlog() { for i in $(seq 200); do grep -q -- "$2" "$1" 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $2 in $1"; return 1; }
waitgone() { for i in $(seq 200); do kill -0 $1 2>/dev/null || return 0; sleep 0.05; done; echo "TIMEOUT waiting for exit"; return 1; }
nb() { sed 's/started: BusyBox .*/started: BANNER/'; }
trap 'rm -f err' EXIT
ip link set v0 up
bb ifplugd -n -s -i v0 -r ./act.sh -u 0 -d 0 2>err & P=$!
waitlog err "link is down"
ip link set v1 up
waitlog act.log "v0 up"
waitlog err "exit code"
ip link set v1 down
waitlog act.log "v0 down"
waitlog err "exit code: 0
" 
sleep 0.2
kill -TERM $P; wait $P; echo rc=$?
nb < err; cat act.log
EOF_INNER
unshare -rnm bash t_inner.sh
## ifplugd -l runs down at start [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
cat > act.sh <<'E'
#!/bin/sh
echo "act: $* prev=$IFPLUGD_PREVIOUS cur=$IFPLUGD_CURRENT" >> "${0%/*}/act.log"
exit ${ACT_RC:-0}
E
chmod +x act.sh
: > act.log
# waitlog FILE PATTERN: up to 10 s
waitlog() { for i in $(seq 200); do grep -q -- "$2" "$1" 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $2 in $1"; return 1; }
waitgone() { for i in $(seq 200); do kill -0 $1 2>/dev/null || return 0; sleep 0.05; done; echo "TIMEOUT waiting for exit"; return 1; }
nb() { sed 's/started: BusyBox .*/started: BANNER/'; }
trap 'rm -f err' EXIT
ip link set v0 up
bb ifplugd -n -s -l -i v0 -r ./act.sh 2>err & P=$!
waitlog act.log "v0 down"
waitlog err "exit code"
kill -TERM $P; wait $P; echo rc=$?
nb < err; cat act.log
EOF_INNER
unshare -rnm bash t_inner.sh
## ifplugd -p no startup script [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
cat > act.sh <<'E'
#!/bin/sh
echo "act: $* prev=$IFPLUGD_PREVIOUS cur=$IFPLUGD_CURRENT" >> "${0%/*}/act.log"
exit ${ACT_RC:-0}
E
chmod +x act.sh
: > act.log
# waitlog FILE PATTERN: up to 10 s
waitlog() { for i in $(seq 200); do grep -q -- "$2" "$1" 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $2 in $1"; return 1; }
waitgone() { for i in $(seq 200); do kill -0 $1 2>/dev/null || return 0; sleep 0.05; done; echo "TIMEOUT waiting for exit"; return 1; }
nb() { sed 's/started: BusyBox .*/started: BANNER/'; }
trap 'rm -f err' EXIT
ip link set v1 up; ip link set v0 up
bb ifplugd -n -s -p -i v0 -r ./act.sh 2>err & P=$!
waitlog err "link is up"
sleep 0.3
kill -TERM $P; wait $P; echo rc=$?
nb < err; cat act.log
EOF_INNER
unshare -rnm bash t_inner.sh
## ifplugd -q no shutdown script [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
cat > act.sh <<'E'
#!/bin/sh
echo "act: $* prev=$IFPLUGD_PREVIOUS cur=$IFPLUGD_CURRENT" >> "${0%/*}/act.log"
exit ${ACT_RC:-0}
E
chmod +x act.sh
: > act.log
# waitlog FILE PATTERN: up to 10 s
waitlog() { for i in $(seq 200); do grep -q -- "$2" "$1" 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $2 in $1"; return 1; }
waitgone() { for i in $(seq 200); do kill -0 $1 2>/dev/null || return 0; sleep 0.05; done; echo "TIMEOUT waiting for exit"; return 1; }
nb() { sed 's/started: BusyBox .*/started: BANNER/'; }
trap 'rm -f err' EXIT
ip link set v1 up; ip link set v0 up
bb ifplugd -n -s -q -i v0 -r ./act.sh 2>err & P=$!
waitlog err "exit code"
kill -TERM $P; wait $P; echo rc=$?
nb < err; cat act.log
EOF_INNER
unshare -rnm bash t_inner.sh
## ifplugd QUIT skips shutdown script [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
cat > act.sh <<'E'
#!/bin/sh
echo "act: $* prev=$IFPLUGD_PREVIOUS cur=$IFPLUGD_CURRENT" >> "${0%/*}/act.log"
exit ${ACT_RC:-0}
E
chmod +x act.sh
: > act.log
# waitlog FILE PATTERN: up to 10 s
waitlog() { for i in $(seq 200); do grep -q -- "$2" "$1" 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $2 in $1"; return 1; }
waitgone() { for i in $(seq 200); do kill -0 $1 2>/dev/null || return 0; sleep 0.05; done; echo "TIMEOUT waiting for exit"; return 1; }
nb() { sed 's/started: BusyBox .*/started: BANNER/'; }
trap 'rm -f err' EXIT
ip link set v1 up; ip link set v0 up
bb ifplugd -n -s -i v0 -r ./act.sh 2>err & P=$!
waitlog err "exit code"
kill -QUIT $P; wait $P; echo rc=$?
nb < err; cat act.log
EOF_INNER
unshare -rnm bash t_inner.sh
## ifplugd HUP is ignored [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
cat > act.sh <<'E'
#!/bin/sh
echo "act: $* prev=$IFPLUGD_PREVIOUS cur=$IFPLUGD_CURRENT" >> "${0%/*}/act.log"
exit ${ACT_RC:-0}
E
chmod +x act.sh
: > act.log
# waitlog FILE PATTERN: up to 10 s
waitlog() { for i in $(seq 200); do grep -q -- "$2" "$1" 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $2 in $1"; return 1; }
waitgone() { for i in $(seq 200); do kill -0 $1 2>/dev/null || return 0; sleep 0.05; done; echo "TIMEOUT waiting for exit"; return 1; }
nb() { sed 's/started: BusyBox .*/started: BANNER/'; }
trap 'rm -f err' EXIT
ip link set v1 up; ip link set v0 up
bb ifplugd -n -s -i v0 -r ./act.sh 2>err & P=$!
waitlog err "exit code"
kill -HUP $P; sleep 0.5; kill -0 $P && echo alive
kill -TERM $P; wait $P; echo rc=$?
nb < err; cat act.log
EOF_INNER
unshare -rnm bash t_inner.sh
## ifplugd script fails [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
cat > act.sh <<'E'
#!/bin/sh
echo "act: $* prev=$IFPLUGD_PREVIOUS cur=$IFPLUGD_CURRENT" >> "${0%/*}/act.log"
exit ${ACT_RC:-0}
E
chmod +x act.sh
: > act.log
# waitlog FILE PATTERN: up to 10 s
waitlog() { for i in $(seq 200); do grep -q -- "$2" "$1" 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $2 in $1"; return 1; }
waitgone() { for i in $(seq 200); do kill -0 $1 2>/dev/null || return 0; sleep 0.05; done; echo "TIMEOUT waiting for exit"; return 1; }
nb() { sed 's/started: BusyBox .*/started: BANNER/'; }
trap 'rm -f err' EXIT
ip link set v1 up; ip link set v0 up
ACT_RC=3 bb ifplugd -n -s -i v0 -r ./act.sh 2>&1 | nb; echo rc=${PIPESTATUS[0]}
cat act.log
EOF_INNER
unshare -rnm bash t_inner.sh
## ifplugd -I ignores script failure [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
cat > act.sh <<'E'
#!/bin/sh
echo "act: $* prev=$IFPLUGD_PREVIOUS cur=$IFPLUGD_CURRENT" >> "${0%/*}/act.log"
exit ${ACT_RC:-0}
E
chmod +x act.sh
: > act.log
# waitlog FILE PATTERN: up to 10 s
waitlog() { for i in $(seq 200); do grep -q -- "$2" "$1" 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $2 in $1"; return 1; }
waitgone() { for i in $(seq 200); do kill -0 $1 2>/dev/null || return 0; sleep 0.05; done; echo "TIMEOUT waiting for exit"; return 1; }
nb() { sed 's/started: BusyBox .*/started: BANNER/'; }
trap 'rm -f err' EXIT
ip link set v1 up; ip link set v0 up
ACT_RC=3 bb ifplugd -n -s -I -i v0 -r ./act.sh 2>err & P=$!
waitlog err "exit code"
kill -TERM $P; wait $P; echo rc=$?
nb < err; cat act.log
EOF_INNER
unshare -rnm bash t_inner.sh
## ifplugd script missing [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
cat > act.sh <<'E'
#!/bin/sh
echo "act: $* prev=$IFPLUGD_PREVIOUS cur=$IFPLUGD_CURRENT" >> "${0%/*}/act.log"
exit ${ACT_RC:-0}
E
chmod +x act.sh
: > act.log
# waitlog FILE PATTERN: up to 10 s
waitlog() { for i in $(seq 200); do grep -q -- "$2" "$1" 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $2 in $1"; return 1; }
waitgone() { for i in $(seq 200); do kill -0 $1 2>/dev/null || return 0; sleep 0.05; done; echo "TIMEOUT waiting for exit"; return 1; }
nb() { sed 's/started: BusyBox .*/started: BANNER/'; }
trap 'rm -f err' EXIT
ip link set v1 up; ip link set v0 up
bb ifplugd -n -s -i v0 -r ./nosuch.sh 2>&1 | nb; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rnm bash t_inner.sh
## ifplugd -x extra argument [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
cat > act.sh <<'E'
#!/bin/sh
echo "act: $* prev=$IFPLUGD_PREVIOUS cur=$IFPLUGD_CURRENT" >> "${0%/*}/act.log"
exit ${ACT_RC:-0}
E
chmod +x act.sh
: > act.log
# waitlog FILE PATTERN: up to 10 s
waitlog() { for i in $(seq 200); do grep -q -- "$2" "$1" 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $2 in $1"; return 1; }
waitgone() { for i in $(seq 200); do kill -0 $1 2>/dev/null || return 0; sleep 0.05; done; echo "TIMEOUT waiting for exit"; return 1; }
nb() { sed 's/started: BusyBox .*/started: BANNER/'; }
trap 'rm -f err' EXIT
ip link set v1 up; ip link set v0 up
bb ifplugd -n -s -x extra -i v0 -r ./act.sh 2>err & P=$!
waitlog err "exit code"
kill -TERM $P; wait $P; echo rc=$?
nb < err; cat act.log
EOF_INNER
unshare -rnm bash t_inner.sh
## ifplugd -m i [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
cat > act.sh <<'E'
#!/bin/sh
echo "act: $* prev=$IFPLUGD_PREVIOUS cur=$IFPLUGD_CURRENT" >> "${0%/*}/act.log"
exit ${ACT_RC:-0}
E
chmod +x act.sh
: > act.log
# waitlog FILE PATTERN: up to 10 s
waitlog() { for i in $(seq 200); do grep -q -- "$2" "$1" 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $2 in $1"; return 1; }
waitgone() { for i in $(seq 200); do kill -0 $1 2>/dev/null || return 0; sleep 0.05; done; echo "TIMEOUT waiting for exit"; return 1; }
nb() { sed 's/started: BusyBox .*/started: BANNER/'; }
trap 'rm -f err' EXIT
ip link set v1 up; ip link set v0 up
bb ifplugd -n -s -m i -i v0 -r ./act.sh 2>err & P=$!
waitlog err "exit code"
kill -TERM $P; wait $P; echo rc=$?
nb < err; cat act.log
EOF_INNER
unshare -rnm bash t_inner.sh
## ifplugd -m e [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
cat > act.sh <<'E'
#!/bin/sh
echo "act: $* prev=$IFPLUGD_PREVIOUS cur=$IFPLUGD_CURRENT" >> "${0%/*}/act.log"
exit ${ACT_RC:-0}
E
chmod +x act.sh
: > act.log
# waitlog FILE PATTERN: up to 10 s
waitlog() { for i in $(seq 200); do grep -q -- "$2" "$1" 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $2 in $1"; return 1; }
waitgone() { for i in $(seq 200); do kill -0 $1 2>/dev/null || return 0; sleep 0.05; done; echo "TIMEOUT waiting for exit"; return 1; }
nb() { sed 's/started: BusyBox .*/started: BANNER/'; }
trap 'rm -f err' EXIT
ip link set v1 up; ip link set v0 up
bb ifplugd -n -s -m ethtool -i v0 -r ./act.sh 2>err & P=$!
waitlog err "exit code"
kill -TERM $P; wait $P; echo rc=$?
nb < err; cat act.log
EOF_INNER
unshare -rnm bash t_inner.sh
## ifplugd -m m fails [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
cat > act.sh <<'E'
#!/bin/sh
echo "act: $* prev=$IFPLUGD_PREVIOUS cur=$IFPLUGD_CURRENT" >> "${0%/*}/act.log"
exit ${ACT_RC:-0}
E
chmod +x act.sh
: > act.log
# waitlog FILE PATTERN: up to 10 s
waitlog() { for i in $(seq 200); do grep -q -- "$2" "$1" 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $2 in $1"; return 1; }
waitgone() { for i in $(seq 200); do kill -0 $1 2>/dev/null || return 0; sleep 0.05; done; echo "TIMEOUT waiting for exit"; return 1; }
nb() { sed 's/started: BusyBox .*/started: BANNER/'; }
trap 'rm -f err' EXIT
ip link set v1 up; ip link set v0 up
bb ifplugd -n -s -m mii -i v0 -r ./act.sh 2>&1 | nb; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rnm bash t_inner.sh
## ifplugd -m p fails [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
cat > act.sh <<'E'
#!/bin/sh
echo "act: $* prev=$IFPLUGD_PREVIOUS cur=$IFPLUGD_CURRENT" >> "${0%/*}/act.log"
exit ${ACT_RC:-0}
E
chmod +x act.sh
: > act.log
# waitlog FILE PATTERN: up to 10 s
waitlog() { for i in $(seq 200); do grep -q -- "$2" "$1" 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $2 in $1"; return 1; }
waitgone() { for i in $(seq 200); do kill -0 $1 2>/dev/null || return 0; sleep 0.05; done; echo "TIMEOUT waiting for exit"; return 1; }
nb() { sed 's/started: BusyBox .*/started: BANNER/'; }
trap 'rm -f err' EXIT
ip link set v1 up; ip link set v0 up
bb ifplugd -n -s -m p -i v0 -r ./act.sh 2>&1 | nb; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rnm bash t_inner.sh
## ifplugd -m w fails [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
cat > act.sh <<'E'
#!/bin/sh
echo "act: $* prev=$IFPLUGD_PREVIOUS cur=$IFPLUGD_CURRENT" >> "${0%/*}/act.log"
exit ${ACT_RC:-0}
E
chmod +x act.sh
: > act.log
# waitlog FILE PATTERN: up to 10 s
waitlog() { for i in $(seq 200); do grep -q -- "$2" "$1" 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $2 in $1"; return 1; }
waitgone() { for i in $(seq 200); do kill -0 $1 2>/dev/null || return 0; sleep 0.05; done; echo "TIMEOUT waiting for exit"; return 1; }
nb() { sed 's/started: BusyBox .*/started: BANNER/'; }
trap 'rm -f err' EXIT
ip link set v1 up; ip link set v0 up
bb ifplugd -n -s -m w -i v0 -r ./act.sh 2>&1 | nb; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rnm bash t_inner.sh
## ifplugd -m m -f treats failure as down [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
cat > act.sh <<'E'
#!/bin/sh
echo "act: $* prev=$IFPLUGD_PREVIOUS cur=$IFPLUGD_CURRENT" >> "${0%/*}/act.log"
exit ${ACT_RC:-0}
E
chmod +x act.sh
: > act.log
# waitlog FILE PATTERN: up to 10 s
waitlog() { for i in $(seq 200); do grep -q -- "$2" "$1" 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $2 in $1"; return 1; }
waitgone() { for i in $(seq 200); do kill -0 $1 2>/dev/null || return 0; sleep 0.05; done; echo "TIMEOUT waiting for exit"; return 1; }
nb() { sed 's/started: BusyBox .*/started: BANNER/'; }
trap 'rm -f err' EXIT
ip link set v1 up; ip link set v0 up
bb ifplugd -n -s -f -m m -i v0 -r ./act.sh 2>err & P=$!
waitlog err "link is down"
kill -TERM $P; wait $P; echo rc=$?
nb < err | sort | uniq -c | sed 's/^ *[0-9]* //' | sort; cat act.log
EOF_INNER
unshare -rnm bash t_inner.sh
## ifplugd -m m -F treats failure as up [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
cat > act.sh <<'E'
#!/bin/sh
echo "act: $* prev=$IFPLUGD_PREVIOUS cur=$IFPLUGD_CURRENT" >> "${0%/*}/act.log"
exit ${ACT_RC:-0}
E
chmod +x act.sh
: > act.log
# waitlog FILE PATTERN: up to 10 s
waitlog() { for i in $(seq 200); do grep -q -- "$2" "$1" 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $2 in $1"; return 1; }
waitgone() { for i in $(seq 200); do kill -0 $1 2>/dev/null || return 0; sleep 0.05; done; echo "TIMEOUT waiting for exit"; return 1; }
nb() { sed 's/started: BusyBox .*/started: BANNER/'; }
trap 'rm -f err' EXIT
ip link set v1 up; ip link set v0 up
bb ifplugd -n -s -F -m m -i v0 -r ./act.sh 2>err & P=$!
waitlog err "exit code"
kill -TERM $P; wait $P; echo rc=$?
nb < err | sort -u; cat act.log
EOF_INNER
unshare -rnm bash t_inner.sh
## ifplugd -M interface appears and disappears [timeout=30]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
cat > act.sh <<'E'
#!/bin/sh
echo "act: $* prev=$IFPLUGD_PREVIOUS cur=$IFPLUGD_CURRENT" >> "${0%/*}/act.log"
exit ${ACT_RC:-0}
E
chmod +x act.sh
: > act.log
# waitlog FILE PATTERN: up to 10 s
waitlog() { for i in $(seq 200); do grep -q -- "$2" "$1" 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $2 in $1"; return 1; }
waitgone() { for i in $(seq 200); do kill -0 $1 2>/dev/null || return 0; sleep 0.05; done; echo "TIMEOUT waiting for exit"; return 1; }
nb() { sed 's/started: BusyBox .*/started: BANNER/'; }
trap 'rm -f err' EXIT
bb ifplugd -n -s -M -i x0 -r ./act.sh -u 0 -d 0 2>err & P=$!
waitlog err "waiting"
ip link add x0 type veth peer name x1
ip link set x1 up
waitlog act.log "x0 up"
waitlog err "exit code"
ip link del x0
waitlog act.log "x0 down"
sleep 0.3
kill -TERM $P; wait $P; echo rc=$?
# whether the kernel's down and delete notices come in one read or two decides between
# "disappeared" and an ENODEV from the up attempt: keep only the lines that do not depend on it
nb < err | grep -v -e 'upping interface' -e 'No such device' -e "can't detect" -e 'disappeared'; cat act.log
EOF_INNER
unshare -rnm bash t_inner.sh
## ifplugd -M -A does not up new interface [timeout=30]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
cat > act.sh <<'E'
#!/bin/sh
echo "act: $* prev=$IFPLUGD_PREVIOUS cur=$IFPLUGD_CURRENT" >> "${0%/*}/act.log"
exit ${ACT_RC:-0}
E
chmod +x act.sh
: > act.log
# waitlog FILE PATTERN: up to 10 s
waitlog() { for i in $(seq 200); do grep -q -- "$2" "$1" 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $2 in $1"; return 1; }
waitgone() { for i in $(seq 200); do kill -0 $1 2>/dev/null || return 0; sleep 0.05; done; echo "TIMEOUT waiting for exit"; return 1; }
nb() { sed 's/started: BusyBox .*/started: BANNER/'; }
trap 'rm -f err' EXIT
bb ifplugd -n -s -M -A -a -i x0 -r ./act.sh -u 0 -d 0 2>err & P=$!
waitlog err "waiting"
ip link add x0 type veth peer name x1
waitlog err "appeared"
sleep 1.5
kill -TERM $P; wait $P; echo rc=$?
nb < err; cat act.log
ip -o link show x0 | grep -o '<[A-Z,_-]*>'
EOF_INNER
unshare -rnm bash t_inner.sh
## ifplugd -M existing interface [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
cat > act.sh <<'E'
#!/bin/sh
echo "act: $* prev=$IFPLUGD_PREVIOUS cur=$IFPLUGD_CURRENT" >> "${0%/*}/act.log"
exit ${ACT_RC:-0}
E
chmod +x act.sh
: > act.log
# waitlog FILE PATTERN: up to 10 s
waitlog() { for i in $(seq 200); do grep -q -- "$2" "$1" 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $2 in $1"; return 1; }
waitgone() { for i in $(seq 200); do kill -0 $1 2>/dev/null || return 0; sleep 0.05; done; echo "TIMEOUT waiting for exit"; return 1; }
nb() { sed 's/started: BusyBox .*/started: BANNER/'; }
trap 'rm -f err' EXIT
ip link set v1 up; ip link set v0 up
bb ifplugd -n -s -M -i v0 -r ./act.sh 2>err & P=$!
waitlog err "exit code"
kill -TERM $P; wait $P; echo rc=$?
nb < err; cat act.log
EOF_INNER
unshare -rnm bash t_inner.sh
## ifplugd daemon and -k [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
cat > act.sh <<'E'
#!/bin/sh
echo "act: $* prev=$IFPLUGD_PREVIOUS cur=$IFPLUGD_CURRENT" >> "${0%/*}/act.log"
exit ${ACT_RC:-0}
E
chmod +x act.sh
: > act.log
# waitlog FILE PATTERN: up to 10 s
waitlog() { for i in $(seq 200); do grep -q -- "$2" "$1" 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $2 in $1"; return 1; }
waitgone() { for i in $(seq 200); do kill -0 $1 2>/dev/null || return 0; sleep 0.05; done; echo "TIMEOUT waiting for exit"; return 1; }
nb() { sed 's/started: BusyBox .*/started: BANNER/'; }
trap 'rm -f err' EXIT
ip link set v1 up; ip link set v0 up
bb ifplugd -s -i v0 -r $PWD/act.sh; echo rc=$?
waitlog act.log "v0 up"
P=$(cat /var/run/ifplugd.v0.pid)
bb ifplugd -k -i v0; echo rc=$?
waitgone $P
cat act.log
ls /var/run
EOF_INNER
unshare -rnm bash t_inner.sh
## ifplugd daemon already running [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
cat > act.sh <<'E'
#!/bin/sh
echo "act: $* prev=$IFPLUGD_PREVIOUS cur=$IFPLUGD_CURRENT" >> "${0%/*}/act.log"
exit ${ACT_RC:-0}
E
chmod +x act.sh
: > act.log
# waitlog FILE PATTERN: up to 10 s
waitlog() { for i in $(seq 200); do grep -q -- "$2" "$1" 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $2 in $1"; return 1; }
waitgone() { for i in $(seq 200); do kill -0 $1 2>/dev/null || return 0; sleep 0.05; done; echo "TIMEOUT waiting for exit"; return 1; }
nb() { sed 's/started: BusyBox .*/started: BANNER/'; }
trap 'rm -f err' EXIT
ip link set v1 up; ip link set v0 up
bb ifplugd -n -s -i v0 -r ./act.sh 2>err & P=$!
waitlog err "exit code"
bb ifplugd -n -s -i v0 -r ./act.sh; echo rc=$?
kill -TERM $P; wait $P
EOF_INNER
unshare -rnm bash t_inner.sh
## ifplugd stale pidfile [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
cat > act.sh <<'E'
#!/bin/sh
echo "act: $* prev=$IFPLUGD_PREVIOUS cur=$IFPLUGD_CURRENT" >> "${0%/*}/act.log"
exit ${ACT_RC:-0}
E
chmod +x act.sh
: > act.log
# waitlog FILE PATTERN: up to 10 s
waitlog() { for i in $(seq 200); do grep -q -- "$2" "$1" 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $2 in $1"; return 1; }
waitgone() { for i in $(seq 200); do kill -0 $1 2>/dev/null || return 0; sleep 0.05; done; echo "TIMEOUT waiting for exit"; return 1; }
nb() { sed 's/started: BusyBox .*/started: BANNER/'; }
trap 'rm -f err' EXIT
echo 999999 > /var/run/ifplugd.v0.pid
ip link set v1 up; ip link set v0 up
bb ifplugd -n -s -i v0 -r ./act.sh 2>err & P=$!
waitlog err "exit code"
cat /var/run/ifplugd.v0.pid | grep -c "^$P$"
kill -TERM $P; wait $P; echo rc=$?
ls /var/run
EOF_INNER
unshare -rnm bash t_inner.sh
## ifplugd garbage pidfile [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
cat > act.sh <<'E'
#!/bin/sh
echo "act: $* prev=$IFPLUGD_PREVIOUS cur=$IFPLUGD_CURRENT" >> "${0%/*}/act.log"
exit ${ACT_RC:-0}
E
chmod +x act.sh
: > act.log
# waitlog FILE PATTERN: up to 10 s
waitlog() { for i in $(seq 200); do grep -q -- "$2" "$1" 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $2 in $1"; return 1; }
waitgone() { for i in $(seq 200); do kill -0 $1 2>/dev/null || return 0; sleep 0.05; done; echo "TIMEOUT waiting for exit"; return 1; }
nb() { sed 's/started: BusyBox .*/started: BANNER/'; }
trap 'rm -f err' EXIT
echo abc > /var/run/ifplugd.v0.pid
ip link set v1 up; ip link set v0 up
bb ifplugd -n -s -i v0 -r ./act.sh 2>err & P=$!
waitlog err "exit code"
kill -TERM $P; wait $P; echo rc=$?
nb < err
EOF_INNER
unshare -rnm bash t_inner.sh
## ifplugd -k with garbage pidfile
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
mount -t tmpfs none /run
ip link add v0 address 02:00:00:00:00:01 type veth peer name v1 address 02:00:00:00:00:02
cat > act.sh <<'E'
#!/bin/sh
echo "act: $* prev=$IFPLUGD_PREVIOUS cur=$IFPLUGD_CURRENT" >> "${0%/*}/act.log"
exit ${ACT_RC:-0}
E
chmod +x act.sh
: > act.log
# waitlog FILE PATTERN: up to 10 s
waitlog() { for i in $(seq 200); do grep -q -- "$2" "$1" 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $2 in $1"; return 1; }
waitgone() { for i in $(seq 200); do kill -0 $1 2>/dev/null || return 0; sleep 0.05; done; echo "TIMEOUT waiting for exit"; return 1; }
nb() { sed 's/started: BusyBox .*/started: BANNER/'; }
trap 'rm -f err' EXIT
echo abc > /var/run/ifplugd.v0.pid
bb ifplugd -k -i v0; echo rc=$?
EOF_INNER
unshare -rnm bash t_inner.sh
