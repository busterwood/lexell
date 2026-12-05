## svok without arguments
export PATH="$PATH:$BB_LINKS" SVDIR="$PWD"
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 120 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
nm() { sed -E 's/[0-9]+s\b/Ns/g; s/\(pid [0-9]+\)/(pid P)/g; s/pid [0-9]+/pid P/g'; }
mksvc() { mkdir -p "$1"; printf '#!/bin/sh\n%s\n' "$2" > "$1/run"; chmod +x "$1/run"; }
start() { runsv "$1" 2>>"$1.err" & RP=$!; wf "[ -p $1/supervise/ok ]"; }
fin() { kill $RP 2>/dev/null; wait $RP 2>/dev/null; }
clean() { rm -rf */supervise */log/supervise *.err; }
svok; echo "rc=$?"

## svok missing directory
export PATH="$PATH:$BB_LINKS" SVDIR="$PWD"
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 120 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
nm() { sed -E 's/[0-9]+s\b/Ns/g; s/\(pid [0-9]+\)/(pid P)/g; s/pid [0-9]+/pid P/g'; }
mksvc() { mkdir -p "$1"; printf '#!/bin/sh\n%s\n' "$2" > "$1/run"; chmod +x "$1/run"; }
start() { runsv "$1" 2>>"$1.err" & RP=$!; wf "[ -p $1/supervise/ok ]"; }
fin() { kill $RP 2>/dev/null; wait $RP 2>/dev/null; }
clean() { rm -rf */supervise */log/supervise *.err; }
svok ./nosuch; echo "rc=$?"
svok /nosuch/dir; echo "rc=$?"
svok nosuch; echo "rc=$?"

## svok directory without supervise
export PATH="$PATH:$BB_LINKS" SVDIR="$PWD"
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 120 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
nm() { sed -E 's/[0-9]+s\b/Ns/g; s/\(pid [0-9]+\)/(pid P)/g; s/pid [0-9]+/pid P/g'; }
mksvc() { mkdir -p "$1"; printf '#!/bin/sh\n%s\n' "$2" > "$1/run"; chmod +x "$1/run"; }
start() { runsv "$1" 2>>"$1.err" & RP=$!; wf "[ -p $1/supervise/ok ]"; }
fin() { kill $RP 2>/dev/null; wait $RP 2>/dev/null; }
clean() { rm -rf */supervise */log/supervise *.err; }
mkdir s; svok ./s; echo "rc=$?"

## svok supervise/ok is a plain file
export PATH="$PATH:$BB_LINKS" SVDIR="$PWD"
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 120 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
nm() { sed -E 's/[0-9]+s\b/Ns/g; s/\(pid [0-9]+\)/(pid P)/g; s/pid [0-9]+/pid P/g'; }
mksvc() { mkdir -p "$1"; printf '#!/bin/sh\n%s\n' "$2" > "$1/run"; chmod +x "$1/run"; }
start() { runsv "$1" 2>>"$1.err" & RP=$!; wf "[ -p $1/supervise/ok ]"; }
fin() { kill $RP 2>/dev/null; wait $RP 2>/dev/null; }
clean() { rm -rf */supervise */log/supervise *.err; }
mkdir -p s/supervise; : > s/supervise/ok; svok ./s; echo "rc=$?"

## svok fifo without reader blocks
export PATH="$PATH:$BB_LINKS" SVDIR="$PWD"
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 120 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
nm() { sed -E 's/[0-9]+s\b/Ns/g; s/\(pid [0-9]+\)/(pid P)/g; s/pid [0-9]+/pid P/g'; }
mksvc() { mkdir -p "$1"; printf '#!/bin/sh\n%s\n' "$2" > "$1/run"; chmod +x "$1/run"; }
start() { runsv "$1" 2>>"$1.err" & RP=$!; wf "[ -p $1/supervise/ok ]"; }
fin() { kill $RP 2>/dev/null; wait $RP 2>/dev/null; }
clean() { rm -rf */supervise */log/supervise *.err; }
mkdir -p s/supervise; mkfifo s/supervise/ok; timeout 1 svok ./s; echo "rc=$?"

## svok with unreadable fifo
export PATH="$PATH:$BB_LINKS" SVDIR="$PWD"
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 120 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
nm() { sed -E 's/[0-9]+s\b/Ns/g; s/\(pid [0-9]+\)/(pid P)/g; s/pid [0-9]+/pid P/g'; }
mksvc() { mkdir -p "$1"; printf '#!/bin/sh\n%s\n' "$2" > "$1/run"; chmod +x "$1/run"; }
start() { runsv "$1" 2>>"$1.err" & RP=$!; wf "[ -p $1/supervise/ok ]"; }
fin() { kill $RP 2>/dev/null; wait $RP 2>/dev/null; }
clean() { rm -rf */supervise */log/supervise *.err; }
mkdir -p s/supervise; mkfifo s/supervise/ok; chmod 0 s/supervise/ok; svok ./s; echo "rc=$?"

## svok with a running runsv [timeout=20]
export PATH="$PATH:$BB_LINKS" SVDIR="$PWD"
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 120 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
nm() { sed -E 's/[0-9]+s\b/Ns/g; s/\(pid [0-9]+\)/(pid P)/g; s/pid [0-9]+/pid P/g'; }
mksvc() { mkdir -p "$1"; printf '#!/bin/sh\n%s\n' "$2" > "$1/run"; chmod +x "$1/run"; }
start() { runsv "$1" 2>>"$1.err" & RP=$!; wf "[ -p $1/supervise/ok ]"; }
fin() { kill $RP 2>/dev/null; wait $RP 2>/dev/null; }
clean() { rm -rf */supervise */log/supervise *.err; }
mksvc s 'exec sleep 30'
start s
svok ./s; echo "rc=$?"
svok s; echo "rc=$?"
svok $PWD/s; echo "rc=$?"
svok s/; echo "rc=$?"
sv x s; wait $RP; timeout 1 svok ./s; echo "rc=$?"; clean

## svok extra arguments are ignored [timeout=20]
export PATH="$PATH:$BB_LINKS" SVDIR="$PWD"
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 120 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
nm() { sed -E 's/[0-9]+s\b/Ns/g; s/\(pid [0-9]+\)/(pid P)/g; s/pid [0-9]+/pid P/g'; }
mksvc() { mkdir -p "$1"; printf '#!/bin/sh\n%s\n' "$2" > "$1/run"; chmod +x "$1/run"; }
start() { runsv "$1" 2>>"$1.err" & RP=$!; wf "[ -p $1/supervise/ok ]"; }
fin() { kill $RP 2>/dev/null; wait $RP 2>/dev/null; }
clean() { rm -rf */supervise */log/supervise *.err; }
mksvc s 'exec sleep 30'
start s
svok ./s extra; echo "rc=$?"
sv x s; wait $RP; clean

## svok directory without permission
export PATH="$PATH:$BB_LINKS" SVDIR="$PWD"
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 120 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
nm() { sed -E 's/[0-9]+s\b/Ns/g; s/\(pid [0-9]+\)/(pid P)/g; s/pid [0-9]+/pid P/g'; }
mksvc() { mkdir -p "$1"; printf '#!/bin/sh\n%s\n' "$2" > "$1/run"; chmod +x "$1/run"; }
start() { runsv "$1" 2>>"$1.err" & RP=$!; wf "[ -p $1/supervise/ok ]"; }
fin() { kill $RP 2>/dev/null; wait $RP 2>/dev/null; }
clean() { rm -rf */supervise */log/supervise *.err; }
mkdir s; chmod 0 s; svok ./s; echo "rc=$?"; chmod 755 s
