## sv without arguments
export PATH="$PATH:$BB_LINKS" SVDIR="$PWD"
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 120 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
nm() { sed -E 's/[0-9]+s\b/Ns/g; s/\(pid [0-9]+\)/(pid P)/g; s/pid [0-9]+/pid P/g'; }
mksvc() { mkdir -p "$1"; printf '#!/bin/sh\n%s\n' "$2" > "$1/run"; chmod +x "$1/run"; }
start() { runsv "$1" 2>>"$1.err" & RP=$!; wf "[ -p $1/supervise/ok ]"; }
fin() { kill $RP 2>/dev/null; wait $RP 2>/dev/null; }
clean() { rm -rf */supervise */log/supervise *.err; }
sv; echo "rc=$?"

## sv with only a command
export PATH="$PATH:$BB_LINKS" SVDIR="$PWD"
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 120 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
nm() { sed -E 's/[0-9]+s\b/Ns/g; s/\(pid [0-9]+\)/(pid P)/g; s/pid [0-9]+/pid P/g'; }
mksvc() { mkdir -p "$1"; printf '#!/bin/sh\n%s\n' "$2" > "$1/run"; chmod +x "$1/run"; }
start() { runsv "$1" 2>>"$1.err" & RP=$!; wf "[ -p $1/supervise/ok ]"; }
fin() { kill $RP 2>/dev/null; wait $RP 2>/dev/null; }
clean() { rm -rf */supervise */log/supervise *.err; }
sv up; echo "rc=$?"

## sv unknown command
export PATH="$PATH:$BB_LINKS" SVDIR="$PWD"
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 120 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
nm() { sed -E 's/[0-9]+s\b/Ns/g; s/\(pid [0-9]+\)/(pid P)/g; s/pid [0-9]+/pid P/g'; }
mksvc() { mkdir -p "$1"; printf '#!/bin/sh\n%s\n' "$2" > "$1/run"; chmod +x "$1/run"; }
start() { runsv "$1" 2>>"$1.err" & RP=$!; wf "[ -p $1/supervise/ok ]"; }
fin() { kill $RP 2>/dev/null; wait $RP 2>/dev/null; }
clean() { rm -rf */supervise */log/supervise *.err; }
mkdir s; sv foo s 2>&1 | head -3; echo "rc=$?"

## sv bad services dir
export PATH="$PATH:$BB_LINKS" SVDIR="$PWD"
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 120 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
nm() { sed -E 's/[0-9]+s\b/Ns/g; s/\(pid [0-9]+\)/(pid P)/g; s/pid [0-9]+/pid P/g'; }
mksvc() { mkdir -p "$1"; printf '#!/bin/sh\n%s\n' "$2" > "$1/run"; chmod +x "$1/run"; }
start() { runsv "$1" 2>>"$1.err" & RP=$!; wf "[ -p $1/supervise/ok ]"; }
fin() { kill $RP 2>/dev/null; wait $RP 2>/dev/null; }
clean() { rm -rf */supervise */log/supervise *.err; }
sv status nosuch; echo "rc=$?"
sv status ./nosuch; echo "rc=$?"
sv status /nosuch; echo "rc=$?"
sv up a b c; echo "rc=$?"

## sv runsv not running
export PATH="$PATH:$BB_LINKS" SVDIR="$PWD"
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 120 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
nm() { sed -E 's/[0-9]+s\b/Ns/g; s/\(pid [0-9]+\)/(pid P)/g; s/pid [0-9]+/pid P/g'; }
mksvc() { mkdir -p "$1"; printf '#!/bin/sh\n%s\n' "$2" > "$1/run"; chmod +x "$1/run"; }
start() { runsv "$1" 2>>"$1.err" & RP=$!; wf "[ -p $1/supervise/ok ]"; }
fin() { kill $RP 2>/dev/null; wait $RP 2>/dev/null; }
clean() { rm -rf */supervise */log/supervise *.err; }
mkdir -p s/supervise; mkfifo s/supervise/ok; : > s/supervise/status
sv status s; echo "rc=$?"
sv up s; echo "rc=$?"
sv x s; echo "rc=$?"
sv exit ./s; echo "rc=$?"

## sv no supervise dir
export PATH="$PATH:$BB_LINKS" SVDIR="$PWD"
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 120 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
nm() { sed -E 's/[0-9]+s\b/Ns/g; s/\(pid [0-9]+\)/(pid P)/g; s/pid [0-9]+/pid P/g'; }
mksvc() { mkdir -p "$1"; printf '#!/bin/sh\n%s\n' "$2" > "$1/run"; chmod +x "$1/run"; }
start() { runsv "$1" 2>>"$1.err" & RP=$!; wf "[ -p $1/supervise/ok ]"; }
fin() { kill $RP 2>/dev/null; wait $RP 2>/dev/null; }
clean() { rm -rf */supervise */log/supervise *.err; }
mkdir s
sv status s; echo "rc=$?"
sv up s; echo "rc=$?"
sv x s; echo "rc=$?"

## sv status of a bad status file
export PATH="$PATH:$BB_LINKS" SVDIR="$PWD"
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 120 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
nm() { sed -E 's/[0-9]+s\b/Ns/g; s/\(pid [0-9]+\)/(pid P)/g; s/pid [0-9]+/pid P/g'; }
mksvc() { mkdir -p "$1"; printf '#!/bin/sh\n%s\n' "$2" > "$1/run"; chmod +x "$1/run"; }
start() { runsv "$1" 2>>"$1.err" & RP=$!; wf "[ -p $1/supervise/ok ]"; }
fin() { kill $RP 2>/dev/null; wait $RP 2>/dev/null; }
clean() { rm -rf */supervise */log/supervise *.err; }
mkdir -p s/supervise; mkfifo s/supervise/ok; printf 'short' > s/supervise/status
exec 3<>s/supervise/ok
sv status s | nm; echo "rc=$?"
rm s/supervise/status
sv status s | nm; echo "rc=$?"
exec 3>&-

## sv SVDIR and relative names [timeout=20]
export PATH="$PATH:$BB_LINKS" SVDIR="$PWD"
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 120 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
nm() { sed -E 's/[0-9]+s\b/Ns/g; s/\(pid [0-9]+\)/(pid P)/g; s/pid [0-9]+/pid P/g'; }
mksvc() { mkdir -p "$1"; printf '#!/bin/sh\n%s\n' "$2" > "$1/run"; chmod +x "$1/run"; }
start() { runsv "$1" 2>>"$1.err" & RP=$!; wf "[ -p $1/supervise/ok ]"; }
fin() { kill $RP 2>/dev/null; wait $RP 2>/dev/null; }
clean() { rm -rf */supervise */log/supervise *.err; }
mksvc svcs/a 'exec sleep 30'; mksvc svcs/b 'exec sleep 30'
(cd svcs && runsv a 2>/dev/null & echo $! > ../pa; cd svcs; runsv b 2>/dev/null & echo $! > ../pb)
wf "[ -p svcs/a/supervise/ok ] && [ -p svcs/b/supervise/ok ]"; sleep 0.3
SVDIR=$PWD/svcs sv status a b | nm; echo "rc=$?"
SVDIR=$PWD/svcs sv status ./svcs/a | nm; echo "rc=$?"
sv status svcs/a | nm; echo "rc=$?"
sv status svcs/a/ | nm; echo "rc=$?"
sv status $PWD/svcs/b | nm
SVDIR=$PWD/svcs sv x a b; sleep 0.5
kill $(cat pa pb) 2>/dev/null; wait; rm -rf svcs/*/supervise pa pb

## sv commands and verbose waiting [timeout=30]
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
sv -v d s | nm; echo "rc=$?"
sv -v u s | nm; echo "rc=$?"
sv -v u s | nm; echo "rc=$?"
sv -v p s | nm; echo "rc=$?"
sv -v c s | nm; echo "rc=$?"
sv -v o s | nm; echo "rc=$?"
sv -v x s | nm; echo "rc=$?"
wait $RP; clean

## sv start stop restart [timeout=40]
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
sv stop s | nm; echo "rc=$?"
sv start s | nm; echo "rc=$?"
sv restart s | nm; echo "rc=$?"
wf '[ "$(wc -l < s/out)" -ge 3 ]'; sleep 0.2
sv status s | nm
sv reload s | nm; echo "rc=$?"
sv shutdown s | nm; echo "rc=$?"
wait $RP; echo "wait=$?"; clean

## sv wait times out [timeout=30]
export PATH="$PATH:$BB_LINKS" SVDIR="$PWD"
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 120 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
nm() { sed -E 's/[0-9]+s\b/Ns/g; s/\(pid [0-9]+\)/(pid P)/g; s/pid [0-9]+/pid P/g'; }
mksvc() { mkdir -p "$1"; printf '#!/bin/sh\n%s\n' "$2" > "$1/run"; chmod +x "$1/run"; }
start() { runsv "$1" 2>>"$1.err" & RP=$!; wf "[ -p $1/supervise/ok ]"; }
fin() { kill $RP 2>/dev/null; wait $RP 2>/dev/null; }
clean() { rm -rf */supervise */log/supervise *.err; }
mksvc s 'trap "" TERM; echo start >> out; exec sleep 30'
start s
wf "[ -s s/out ]"; sleep 0.2
sv -w 1 d s | nm; echo "rc=$?"
sv -w 1 v d s | nm; echo "rc=$?"
SVWAIT=1 sv -v d s | nm; echo "rc=$?"
sv k s; sleep 0.3
sv x s; wait $RP; clean

## sv force-stop kills on timeout [timeout=30]
export PATH="$PATH:$BB_LINKS" SVDIR="$PWD"
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 120 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
nm() { sed -E 's/[0-9]+s\b/Ns/g; s/\(pid [0-9]+\)/(pid P)/g; s/pid [0-9]+/pid P/g'; }
mksvc() { mkdir -p "$1"; printf '#!/bin/sh\n%s\n' "$2" > "$1/run"; chmod +x "$1/run"; }
start() { runsv "$1" 2>>"$1.err" & RP=$!; wf "[ -p $1/supervise/ok ]"; }
fin() { kill $RP 2>/dev/null; wait $RP 2>/dev/null; }
clean() { rm -rf */supervise */log/supervise *.err; }
mksvc s 'trap "" TERM; echo start >> out; exec sleep 30'
start s
wf "[ -s s/out ]"; sleep 0.2
sv -w 1 force-stop s | nm; echo "rc=$?"
sleep 0.3; sv status s | nm
sv x s; wait $RP; clean

## sv force-restart and force-reload [timeout=60]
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
sv -w 4 force-restart s | nm; echo "rc=$?"
sv -w 4 force-reload s | nm; echo "rc=$?"
sv -w 4 try-restart s | nm; echo "rc=$?"
cat s/out | wc -l
sv -w 3 force-shutdown s | nm; echo "rc=$?"
wait $RP; clean

## sv check [timeout=30]
export PATH="$PATH:$BB_LINKS" SVDIR="$PWD"
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 120 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
nm() { sed -E 's/[0-9]+s\b/Ns/g; s/\(pid [0-9]+\)/(pid P)/g; s/pid [0-9]+/pid P/g'; }
mksvc() { mkdir -p "$1"; printf '#!/bin/sh\n%s\n' "$2" > "$1/run"; chmod +x "$1/run"; }
start() { runsv "$1" 2>>"$1.err" & RP=$!; wf "[ -p $1/supervise/ok ]"; }
fin() { kill $RP 2>/dev/null; wait $RP 2>/dev/null; }
clean() { rm -rf */supervise */log/supervise *.err; }
mksvc s 'exec sleep 30'
start s
wf "[ -s s/supervise/pid ]"; sleep 0.2
sv check s | nm; echo "rc=$?"
printf '#!/bin/sh\nexit 1\n' > s/check; chmod +x s/check
sv -w 1 check s | nm; echo "rc=$?"
printf '#!/bin/sh\nexit 0\n' > s/check
sv check s | nm; echo "rc=$?"
sv x s; wait $RP; clean

## sv status with log and down file [timeout=20]
export PATH="$PATH:$BB_LINKS" SVDIR="$PWD"
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 120 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
nm() { sed -E 's/[0-9]+s\b/Ns/g; s/\(pid [0-9]+\)/(pid P)/g; s/pid [0-9]+/pid P/g'; }
mksvc() { mkdir -p "$1"; printf '#!/bin/sh\n%s\n' "$2" > "$1/run"; chmod +x "$1/run"; }
start() { runsv "$1" 2>>"$1.err" & RP=$!; wf "[ -p $1/supervise/ok ]"; }
fin() { kill $RP 2>/dev/null; wait $RP 2>/dev/null; }
clean() { rm -rf */supervise */log/supervise *.err; }
mkdir -p s/log; mksvc s 'exec sleep 30'; : > s/down; : > s/log/down
printf '#!/bin/sh\nexec cat >/dev/null\n' > s/log/run; chmod +x s/log/run
start s
sleep 0.3
sv status s | nm
sv u s; sleep 0.5; sv status s | nm
sv p s; sleep 0.3; sv status s | nm
sv c s; sv d s; sleep 0.5; sv status s | nm
sv x s; wait $RP; clean

## sv status shows want down and got TERM [timeout=20]
export PATH="$PATH:$BB_LINKS" SVDIR="$PWD"
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 120 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
nm() { sed -E 's/[0-9]+s\b/Ns/g; s/\(pid [0-9]+\)/(pid P)/g; s/pid [0-9]+/pid P/g'; }
mksvc() { mkdir -p "$1"; printf '#!/bin/sh\n%s\n' "$2" > "$1/run"; chmod +x "$1/run"; }
start() { runsv "$1" 2>>"$1.err" & RP=$!; wf "[ -p $1/supervise/ok ]"; }
fin() { kill $RP 2>/dev/null; wait $RP 2>/dev/null; }
clean() { rm -rf */supervise */log/supervise *.err; }
mksvc s 'trap "" TERM; echo start >> out; exec sleep 30'
start s
wf "[ -s s/out ]"; sleep 0.2
sv d s; sleep 0.4; sv status s | nm
sv k s; sleep 0.3; sv status s | nm
sv x s; wait $RP; clean

## sv status of log directory without log run [timeout=20]
export PATH="$PATH:$BB_LINKS" SVDIR="$PWD"
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 120 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
nm() { sed -E 's/[0-9]+s\b/Ns/g; s/\(pid [0-9]+\)/(pid P)/g; s/pid [0-9]+/pid P/g'; }
mksvc() { mkdir -p "$1"; printf '#!/bin/sh\n%s\n' "$2" > "$1/run"; chmod +x "$1/run"; }
start() { runsv "$1" 2>>"$1.err" & RP=$!; wf "[ -p $1/supervise/ok ]"; }
fin() { kill $RP 2>/dev/null; wait $RP 2>/dev/null; }
clean() { rm -rf */supervise */log/supervise *.err; }
mkdir -p s/log; mksvc s 'exec sleep 30'
start s
sleep 0.6
sv status s | nm
sv x s; wait $RP; clean

## sv bad -w value
export PATH="$PATH:$BB_LINKS" SVDIR="$PWD"
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 120 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
nm() { sed -E 's/[0-9]+s\b/Ns/g; s/\(pid [0-9]+\)/(pid P)/g; s/pid [0-9]+/pid P/g'; }
mksvc() { mkdir -p "$1"; printf '#!/bin/sh\n%s\n' "$2" > "$1/run"; chmod +x "$1/run"; }
start() { runsv "$1" 2>>"$1.err" & RP=$!; wf "[ -p $1/supervise/ok ]"; }
fin() { kill $RP 2>/dev/null; wait $RP 2>/dev/null; }
clean() { rm -rf */supervise */log/supervise *.err; }
mkdir s; sv -w x up s; echo "rc=$?"
SVWAIT=zz sv up s; echo "rc=$?"

## sv first character is enough [timeout=30]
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
sv down s; sv up s; sv once s; sv pause s; sv cont s; sv term s; sleep 0.3; sv kill s; sv hup s; sv alarm s; sv interrupt s; sv quit s; sv 1 s; sv 2 s
sv status s | nm
sv exit s; wait $RP; clean

## sv usage on bad r command
export PATH="$PATH:$BB_LINKS" SVDIR="$PWD"
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 120 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
nm() { sed -E 's/[0-9]+s\b/Ns/g; s/\(pid [0-9]+\)/(pid P)/g; s/pid [0-9]+/pid P/g'; }
mksvc() { mkdir -p "$1"; printf '#!/bin/sh\n%s\n' "$2" > "$1/run"; chmod +x "$1/run"; }
start() { runsv "$1" 2>>"$1.err" & RP=$!; wf "[ -p $1/supervise/ok ]"; }
fin() { kill $RP 2>/dev/null; wait $RP 2>/dev/null; }
clean() { rm -rf */supervise */log/supervise *.err; }
mkdir s; sv rx s 2>&1 | head -3; echo "rc=$?"
sv fx s 2>&1 | head -3; echo "rc=$?"

## sv X E D T upper case commands [timeout=40]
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
sv -w 3 T s | nm; echo "rc=$?"
sv -w 3 D s | nm; echo "rc=$?"
sv -w 3 E s | nm; echo "rc=$?"
wait $RP; clean

## sv on service with unreadable status [timeout=20]
export PATH="$PATH:$BB_LINKS" SVDIR="$PWD"
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 120 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
nm() { sed -E 's/[0-9]+s\b/Ns/g; s/\(pid [0-9]+\)/(pid P)/g; s/pid [0-9]+/pid P/g'; }
mksvc() { mkdir -p "$1"; printf '#!/bin/sh\n%s\n' "$2" > "$1/run"; chmod +x "$1/run"; }
start() { runsv "$1" 2>>"$1.err" & RP=$!; wf "[ -p $1/supervise/ok ]"; }
fin() { kill $RP 2>/dev/null; wait $RP 2>/dev/null; }
clean() { rm -rf */supervise */log/supervise *.err; }
mksvc s 'exec sleep 30'
start s
wf "[ -s s/supervise/status ]"; sleep 0.2
chmod 0 s/supervise/status
sv status s | nm; echo "rc=$?"
chmod 600 s/supervise/status
sv x s; wait $RP; clean
