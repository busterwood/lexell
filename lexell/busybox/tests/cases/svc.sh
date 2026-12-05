## svc without arguments
export PATH="$PATH:$BB_LINKS" SVDIR="$PWD"
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 120 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
nm() { sed -E 's/[0-9]+s\b/Ns/g; s/\(pid [0-9]+\)/(pid P)/g; s/pid [0-9]+/pid P/g'; }
mksvc() { mkdir -p "$1"; printf '#!/bin/sh\n%s\n' "$2" > "$1/run"; chmod +x "$1/run"; }
start() { runsv "$1" 2>>"$1.err" & RP=$!; wf "[ -p $1/supervise/ok ]"; }
fin() { kill $RP 2>/dev/null; wait $RP 2>/dev/null; }
clean() { rm -rf */supervise */log/supervise *.err; }
svc; echo "rc=$?"

## svc options but no services
export PATH="$PATH:$BB_LINKS" SVDIR="$PWD"
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 120 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
nm() { sed -E 's/[0-9]+s\b/Ns/g; s/\(pid [0-9]+\)/(pid P)/g; s/pid [0-9]+/pid P/g'; }
mksvc() { mkdir -p "$1"; printf '#!/bin/sh\n%s\n' "$2" > "$1/run"; chmod +x "$1/run"; }
start() { runsv "$1" 2>>"$1.err" & RP=$!; wf "[ -p $1/supervise/ok ]"; }
fin() { kill $RP 2>/dev/null; wait $RP 2>/dev/null; }
clean() { rm -rf */supervise */log/supervise *.err; }
svc -u; echo "rc=$?"

## svc services but no options
export PATH="$PATH:$BB_LINKS" SVDIR="$PWD"
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 120 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
nm() { sed -E 's/[0-9]+s\b/Ns/g; s/\(pid [0-9]+\)/(pid P)/g; s/pid [0-9]+/pid P/g'; }
mksvc() { mkdir -p "$1"; printf '#!/bin/sh\n%s\n' "$2" > "$1/run"; chmod +x "$1/run"; }
start() { runsv "$1" 2>>"$1.err" & RP=$!; wf "[ -p $1/supervise/ok ]"; }
fin() { kill $RP 2>/dev/null; wait $RP 2>/dev/null; }
clean() { rm -rf */supervise */log/supervise *.err; }
svc ./s; echo "rc=$?"

## svc bad option
export PATH="$PATH:$BB_LINKS" SVDIR="$PWD"
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 120 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
nm() { sed -E 's/[0-9]+s\b/Ns/g; s/\(pid [0-9]+\)/(pid P)/g; s/pid [0-9]+/pid P/g'; }
mksvc() { mkdir -p "$1"; printf '#!/bin/sh\n%s\n' "$2" > "$1/run"; chmod +x "$1/run"; }
start() { runsv "$1" 2>>"$1.err" & RP=$!; wf "[ -p $1/supervise/ok ]"; }
fin() { kill $RP 2>/dev/null; wait $RP 2>/dev/null; }
clean() { rm -rf */supervise */log/supervise *.err; }
svc -z ./s; echo "rc=$?"

## svc runsv not running
export PATH="$PATH:$BB_LINKS" SVDIR="$PWD"
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 120 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
nm() { sed -E 's/[0-9]+s\b/Ns/g; s/\(pid [0-9]+\)/(pid P)/g; s/pid [0-9]+/pid P/g'; }
mksvc() { mkdir -p "$1"; printf '#!/bin/sh\n%s\n' "$2" > "$1/run"; chmod +x "$1/run"; }
start() { runsv "$1" 2>>"$1.err" & RP=$!; wf "[ -p $1/supervise/ok ]"; }
fin() { kill $RP 2>/dev/null; wait $RP 2>/dev/null; }
clean() { rm -rf */supervise */log/supervise *.err; }
mkdir s; svc -u ./s; echo "rc=$?"
svc -x ./s; echo "rc=$?"
svc -ud ./s; echo "rc=$?"

## svc controls a service [timeout=30]
export PATH="$PATH:$BB_LINKS" SVDIR="$PWD"
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 120 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
nm() { sed -E 's/[0-9]+s\b/Ns/g; s/\(pid [0-9]+\)/(pid P)/g; s/pid [0-9]+/pid P/g'; }
mksvc() { mkdir -p "$1"; printf '#!/bin/sh\n%s\n' "$2" > "$1/run"; chmod +x "$1/run"; }
start() { runsv "$1" 2>>"$1.err" & RP=$!; wf "[ -p $1/supervise/ok ]"; }
fin() { kill $RP 2>/dev/null; wait $RP 2>/dev/null; }
clean() { rm -rf */supervise */log/supervise *.err; }
mksvc s 'echo start >> out; exec sleep 30'
start s
wf "[ -s s/out ]"; sleep 0.2
svc -d ./s; echo "rc=$?"; sleep 0.5; cat s/supervise/stat
svc -u ./s; echo "rc=$?"; sleep 0.5; cat s/supervise/stat
svc -p ./s; sleep 0.3; cat s/supervise/stat
svc -c ./s; sleep 0.3; cat s/supervise/stat
svc -o ./s; sleep 0.3; cat s/supervise/stat
svc -dk ./s; sleep 0.3; cat s/supervise/stat
svc -x ./s; echo "rc=$?"; wait $RP; echo "wait=$?"; clean

## svc signal options [timeout=30]
export PATH="$PATH:$BB_LINKS" SVDIR="$PWD"
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 120 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
nm() { sed -E 's/[0-9]+s\b/Ns/g; s/\(pid [0-9]+\)/(pid P)/g; s/pid [0-9]+/pid P/g'; }
mksvc() { mkdir -p "$1"; printf '#!/bin/sh\n%s\n' "$2" > "$1/run"; chmod +x "$1/run"; }
start() { runsv "$1" 2>>"$1.err" & RP=$!; wf "[ -p $1/supervise/ok ]"; }
fin() { kill $RP 2>/dev/null; wait $RP 2>/dev/null; }
clean() { rm -rf */supervise */log/supervise *.err; }
mksvc s 'trap "echo HUP >> out" HUP; trap "echo ALRM >> out" ALRM; trap "echo INT >> out" INT; echo up > out; while :; do sleep 0.05; done'
start s
wf "[ -s s/out ]"; sleep 0.3
svc -h ./s; sleep 0.25; svc -a ./s; sleep 0.25; svc -i ./s; sleep 0.25
svc -hai ./s; sleep 0.4
cat s/out
svc -x ./s; sleep 0.5; svc -k ./s; wait $RP; clean

## svc several services [timeout=30]
export PATH="$PATH:$BB_LINKS" SVDIR="$PWD"
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 120 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
nm() { sed -E 's/[0-9]+s\b/Ns/g; s/\(pid [0-9]+\)/(pid P)/g; s/pid [0-9]+/pid P/g'; }
mksvc() { mkdir -p "$1"; printf '#!/bin/sh\n%s\n' "$2" > "$1/run"; chmod +x "$1/run"; }
start() { runsv "$1" 2>>"$1.err" & RP=$!; wf "[ -p $1/supervise/ok ]"; }
fin() { kill $RP 2>/dev/null; wait $RP 2>/dev/null; }
clean() { rm -rf */supervise */log/supervise *.err; }
mksvc a 'echo start >> out; exec sleep 30'; mksvc b 'echo start >> out; exec sleep 30'
start a; RA=$RP; start b; RB=$RP
wf "[ -s a/out ] && [ -s b/out ]"; sleep 0.2
svc -d ./a ./b; sleep 0.5; cat a/supervise/stat b/supervise/stat
svc -u ./a ./nosuch ./b; echo "rc=$?"; sleep 0.3; cat a/supervise/stat b/supervise/stat
svc -x ./a ./b; wait $RA $RB; clean

## svc option -- before services
export PATH="$PATH:$BB_LINKS" SVDIR="$PWD"
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 120 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
nm() { sed -E 's/[0-9]+s\b/Ns/g; s/\(pid [0-9]+\)/(pid P)/g; s/pid [0-9]+/pid P/g'; }
mksvc() { mkdir -p "$1"; printf '#!/bin/sh\n%s\n' "$2" > "$1/run"; chmod +x "$1/run"; }
start() { runsv "$1" 2>>"$1.err" & RP=$!; wf "[ -p $1/supervise/ok ]"; }
fin() { kill $RP 2>/dev/null; wait $RP 2>/dev/null; }
clean() { rm -rf */supervise */log/supervise *.err; }
mkdir ./-s; svc -u -- ./-s; echo "rc=$?"
svc -u -- -s; echo "rc=$?"
