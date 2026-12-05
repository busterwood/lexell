## runsv starts run and writes supervise files [timeout=20]
export PATH="$PATH:$BB_LINKS" SVDIR="$PWD"
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 120 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
nm() { sed -E 's/[0-9]+s\b/Ns/g; s/\(pid [0-9]+\)/(pid P)/g; s/pid [0-9]+/pid P/g'; }
mksvc() { mkdir -p "$1"; printf '#!/bin/sh\n%s\n' "$2" > "$1/run"; chmod +x "$1/run"; }
start() { runsv "$1" 2>>"$1.err" & RP=$!; wf "[ -p $1/supervise/ok ]"; }
fin() { kill $RP 2>/dev/null; wait $RP 2>/dev/null; }
clean() { rm -rf */supervise */log/supervise *.err; }
mksvc s 'echo started >> out; exec sleep 30'
start s
wf "[ -s s/out ]"; wf "[ -s s/supervise/pid ]"
cat s/out; cat s/supervise/stat
test -p s/supervise/ok && echo ok-fifo; test -p s/supervise/control && echo ctl-fifo; test -f s/supervise/lock && echo lock
stat -c '%a %s' s/supervise/status s/supervise/stat s/supervise/lock
p=$(cat s/supervise/pid); tr '\0' ' ' < /proc/$p/cmdline; echo
sv status s | nm
sv x s; wait $RP; echo "rc=$?"
sleep 0.2; ls /proc/$p 2>&1 | head -1 | sed 's/.*No such.*/gone/'
clean; cat s.err 2>/dev/null; rm -f s.err

## runsv without arguments
export PATH="$PATH:$BB_LINKS" SVDIR="$PWD"
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 120 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
nm() { sed -E 's/[0-9]+s\b/Ns/g; s/\(pid [0-9]+\)/(pid P)/g; s/pid [0-9]+/pid P/g'; }
mksvc() { mkdir -p "$1"; printf '#!/bin/sh\n%s\n' "$2" > "$1/run"; chmod +x "$1/run"; }
start() { runsv "$1" 2>>"$1.err" & RP=$!; wf "[ -p $1/supervise/ok ]"; }
fin() { kill $RP 2>/dev/null; wait $RP 2>/dev/null; }
clean() { rm -rf */supervise */log/supervise *.err; }
runsv; echo "rc=$?"

## runsv with two arguments
export PATH="$PATH:$BB_LINKS" SVDIR="$PWD"
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 120 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
nm() { sed -E 's/[0-9]+s\b/Ns/g; s/\(pid [0-9]+\)/(pid P)/g; s/pid [0-9]+/pid P/g'; }
mksvc() { mkdir -p "$1"; printf '#!/bin/sh\n%s\n' "$2" > "$1/run"; chmod +x "$1/run"; }
start() { runsv "$1" 2>>"$1.err" & RP=$!; wf "[ -p $1/supervise/ok ]"; }
fin() { kill $RP 2>/dev/null; wait $RP 2>/dev/null; }
clean() { rm -rf */supervise */log/supervise *.err; }
runsv a b; echo "rc=$?"

## runsv in a missing directory
export PATH="$PATH:$BB_LINKS" SVDIR="$PWD"
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 120 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
nm() { sed -E 's/[0-9]+s\b/Ns/g; s/\(pid [0-9]+\)/(pid P)/g; s/pid [0-9]+/pid P/g'; }
mksvc() { mkdir -p "$1"; printf '#!/bin/sh\n%s\n' "$2" > "$1/run"; chmod +x "$1/run"; }
start() { runsv "$1" 2>>"$1.err" & RP=$!; wf "[ -p $1/supervise/ok ]"; }
fin() { kill $RP 2>/dev/null; wait $RP 2>/dev/null; }
clean() { rm -rf */supervise */log/supervise *.err; }
runsv nodir; echo "rc=$?"

## runsv on a file
export PATH="$PATH:$BB_LINKS" SVDIR="$PWD"
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 120 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
nm() { sed -E 's/[0-9]+s\b/Ns/g; s/\(pid [0-9]+\)/(pid P)/g; s/pid [0-9]+/pid P/g'; }
mksvc() { mkdir -p "$1"; printf '#!/bin/sh\n%s\n' "$2" > "$1/run"; chmod +x "$1/run"; }
start() { runsv "$1" 2>>"$1.err" & RP=$!; wf "[ -p $1/supervise/ok ]"; }
fin() { kill $RP 2>/dev/null; wait $RP 2>/dev/null; }
clean() { rm -rf */supervise */log/supervise *.err; }
echo x > f; runsv f; echo "rc=$?"

## runsv down file keeps the service down [timeout=20]
export PATH="$PATH:$BB_LINKS" SVDIR="$PWD"
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 120 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
nm() { sed -E 's/[0-9]+s\b/Ns/g; s/\(pid [0-9]+\)/(pid P)/g; s/pid [0-9]+/pid P/g'; }
mksvc() { mkdir -p "$1"; printf '#!/bin/sh\n%s\n' "$2" > "$1/run"; chmod +x "$1/run"; }
start() { runsv "$1" 2>>"$1.err" & RP=$!; wf "[ -p $1/supervise/ok ]"; }
fin() { kill $RP 2>/dev/null; wait $RP 2>/dev/null; }
clean() { rm -rf */supervise */log/supervise *.err; }
mksvc s 'echo started >> out; exec sleep 30'; : > s/down
start s
sleep 0.3
cat s/supervise/stat; ls s; sv status s | nm
sv u s; wf "[ -s s/out ]"; wf "grep -q '^run' s/supervise/stat"
cat s/supervise/stat; cat s/out
sv status s | nm
sv x s; wait $RP; echo "rc=$?"; clean

## runsv second instance cannot lock [timeout=20]
export PATH="$PATH:$BB_LINKS" SVDIR="$PWD"
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 120 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
nm() { sed -E 's/[0-9]+s\b/Ns/g; s/\(pid [0-9]+\)/(pid P)/g; s/pid [0-9]+/pid P/g'; }
mksvc() { mkdir -p "$1"; printf '#!/bin/sh\n%s\n' "$2" > "$1/run"; chmod +x "$1/run"; }
start() { runsv "$1" 2>>"$1.err" & RP=$!; wf "[ -p $1/supervise/ok ]"; }
fin() { kill $RP 2>/dev/null; wait $RP 2>/dev/null; }
clean() { rm -rf */supervise */log/supervise *.err; }
mksvc s 'exec sleep 30'
start s
runsv s; echo "rc=$?"
sv x s; wait $RP; clean

## runsv restarts a service that exits [timeout=30]
export PATH="$PATH:$BB_LINKS" SVDIR="$PWD"
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 120 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
nm() { sed -E 's/[0-9]+s\b/Ns/g; s/\(pid [0-9]+\)/(pid P)/g; s/pid [0-9]+/pid P/g'; }
mksvc() { mkdir -p "$1"; printf '#!/bin/sh\n%s\n' "$2" > "$1/run"; chmod +x "$1/run"; }
start() { runsv "$1" 2>>"$1.err" & RP=$!; wf "[ -p $1/supervise/ok ]"; }
fin() { kill $RP 2>/dev/null; wait $RP 2>/dev/null; }
clean() { rm -rf */supervise */log/supervise *.err; }
mksvc s 'echo run >> out; exit 0'
start s
wf "[ $(wc -l < s/out 2>/dev/null || echo 0) -ge 3 ]"
n=$(wc -l < s/out); [ $n -ge 3 ] && echo "restarted at least 3 times"
sv d s; sleep 1.2; cat s/supervise/stat; sv status s | nm
sv x s; wait $RP; echo "rc=$?"; clean

## runsv once runs a service a single time [timeout=20]
export PATH="$PATH:$BB_LINKS" SVDIR="$PWD"
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 120 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
nm() { sed -E 's/[0-9]+s\b/Ns/g; s/\(pid [0-9]+\)/(pid P)/g; s/pid [0-9]+/pid P/g'; }
mksvc() { mkdir -p "$1"; printf '#!/bin/sh\n%s\n' "$2" > "$1/run"; chmod +x "$1/run"; }
start() { runsv "$1" 2>>"$1.err" & RP=$!; wf "[ -p $1/supervise/ok ]"; }
fin() { kill $RP 2>/dev/null; wait $RP 2>/dev/null; }
clean() { rm -rf */supervise */log/supervise *.err; }
mksvc s 'echo run >> out; exit 0'; : > s/down
start s
sv o s; sleep 1.5
cat s/out; cat s/supervise/stat
sv x s; wait $RP; echo "rc=$?"; clean

## runsv finish script gets exit code and status [timeout=20]
export PATH="$PATH:$BB_LINKS" SVDIR="$PWD"
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 120 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
nm() { sed -E 's/[0-9]+s\b/Ns/g; s/\(pid [0-9]+\)/(pid P)/g; s/pid [0-9]+/pid P/g'; }
mksvc() { mkdir -p "$1"; printf '#!/bin/sh\n%s\n' "$2" > "$1/run"; chmod +x "$1/run"; }
start() { runsv "$1" 2>>"$1.err" & RP=$!; wf "[ -p $1/supervise/ok ]"; }
fin() { kill $RP 2>/dev/null; wait $RP 2>/dev/null; }
clean() { rm -rf */supervise */log/supervise *.err; }
mksvc s 'exit 3'
printf '#!/bin/sh\necho "finish $1 $2" >> out\n' > s/finish; chmod +x s/finish
start s
wf "[ -s s/out ]"
sv d s; sleep 0.5
head -1 s/out
sv x s; wait $RP; clean

## runsv finish script after a signal [timeout=20]
export PATH="$PATH:$BB_LINKS" SVDIR="$PWD"
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 120 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
nm() { sed -E 's/[0-9]+s\b/Ns/g; s/\(pid [0-9]+\)/(pid P)/g; s/pid [0-9]+/pid P/g'; }
mksvc() { mkdir -p "$1"; printf '#!/bin/sh\n%s\n' "$2" > "$1/run"; chmod +x "$1/run"; }
start() { runsv "$1" 2>>"$1.err" & RP=$!; wf "[ -p $1/supervise/ok ]"; }
fin() { kill $RP 2>/dev/null; wait $RP 2>/dev/null; }
clean() { rm -rf */supervise */log/supervise *.err; }
mksvc s 'kill -9 $$'
printf '#!/bin/sh\necho "finish $1 $2" >> out\n' > s/finish; chmod +x s/finish
start s
wf "[ -s s/out ]"
sv d s; sleep 0.5
head -1 s/out
sv x s; wait $RP; clean

## runsv finish status shown [timeout=20]
export PATH="$PATH:$BB_LINKS" SVDIR="$PWD"
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 120 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
nm() { sed -E 's/[0-9]+s\b/Ns/g; s/\(pid [0-9]+\)/(pid P)/g; s/pid [0-9]+/pid P/g'; }
mksvc() { mkdir -p "$1"; printf '#!/bin/sh\n%s\n' "$2" > "$1/run"; chmod +x "$1/run"; }
start() { runsv "$1" 2>>"$1.err" & RP=$!; wf "[ -p $1/supervise/ok ]"; }
fin() { kill $RP 2>/dev/null; wait $RP 2>/dev/null; }
clean() { rm -rf */supervise */log/supervise *.err; }
mksvc s 'exit 0'
printf '#!/bin/sh\nsleep 30\n' > s/finish; chmod +x s/finish
start s
wf "grep -q '^finish' s/supervise/stat"
cat s/supervise/stat; sv status s | nm
sv x s; sleep 0.3; sv k s; wait $RP; clean

## runsv passes signals to the service [timeout=30]
export PATH="$PATH:$BB_LINKS" SVDIR="$PWD"
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 120 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
nm() { sed -E 's/[0-9]+s\b/Ns/g; s/\(pid [0-9]+\)/(pid P)/g; s/pid [0-9]+/pid P/g'; }
mksvc() { mkdir -p "$1"; printf '#!/bin/sh\n%s\n' "$2" > "$1/run"; chmod +x "$1/run"; }
start() { runsv "$1" 2>>"$1.err" & RP=$!; wf "[ -p $1/supervise/ok ]"; }
fin() { kill $RP 2>/dev/null; wait $RP 2>/dev/null; }
clean() { rm -rf */supervise */log/supervise *.err; }
mksvc s 'trap "echo HUP >> out" HUP; trap "echo ALRM >> out" ALRM; trap "echo INT >> out" INT; trap "echo QUIT >> out" QUIT; trap "echo USR1 >> out" USR1; trap "echo USR2 >> out" USR2; echo up > out; while :; do sleep 0.05; done'
start s
wf "[ -s s/out ]"; sleep 0.3
for c in h a i q 1 2; do sv $c s; sleep 0.25; done
cat s/out
sv x s; wait $RP; clean

## runsv pause and cont [timeout=20]
export PATH="$PATH:$BB_LINKS" SVDIR="$PWD"
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 120 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
nm() { sed -E 's/[0-9]+s\b/Ns/g; s/\(pid [0-9]+\)/(pid P)/g; s/pid [0-9]+/pid P/g'; }
mksvc() { mkdir -p "$1"; printf '#!/bin/sh\n%s\n' "$2" > "$1/run"; chmod +x "$1/run"; }
start() { runsv "$1" 2>>"$1.err" & RP=$!; wf "[ -p $1/supervise/ok ]"; }
fin() { kill $RP 2>/dev/null; wait $RP 2>/dev/null; }
clean() { rm -rf */supervise */log/supervise *.err; }
mksvc s 'exec sleep 30'
start s
wf "[ -s s/supervise/pid ]"; p=$(cat s/supervise/pid)
sv p s; sleep 0.3; cat s/supervise/stat; sv status s | nm; grep State /proc/$p/status | cut -c1-9
sv c s; sleep 0.3; cat s/supervise/stat; sv status s | nm; grep State /proc/$p/status | cut -c1-9
sv x s; wait $RP; clean

## runsv term and kill [timeout=20]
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
# runsv sleeps 1 s before a restart when the run lasted less than a (wall-clock) second: kill
# the second run more than a second after it started, so neither side sleeps
sv t s; wf '[ "$(wc -l < s/out)" -ge 2 ]'; sleep 1.1; cat s/out
sv k s; sleep 0.3; sv status s | nm
sv x s; wait $RP; clean

## runsv down stops the service with TERM and CONT [timeout=20]
export PATH="$PATH:$BB_LINKS" SVDIR="$PWD"
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 120 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
nm() { sed -E 's/[0-9]+s\b/Ns/g; s/\(pid [0-9]+\)/(pid P)/g; s/pid [0-9]+/pid P/g'; }
mksvc() { mkdir -p "$1"; printf '#!/bin/sh\n%s\n' "$2" > "$1/run"; chmod +x "$1/run"; }
start() { runsv "$1" 2>>"$1.err" & RP=$!; wf "[ -p $1/supervise/ok ]"; }
fin() { kill $RP 2>/dev/null; wait $RP 2>/dev/null; }
clean() { rm -rf */supervise */log/supervise *.err; }
mksvc s 'trap "echo TERM >> out; exit 0" TERM; echo start > out; while :; do sleep 0.05; done'
start s
wf "[ -s s/out ]"; sleep 0.2
sv d s; sleep 0.5
cat s/out; cat s/supervise/stat; sv status s | nm
sv u s; sleep 0.5; cat s/supervise/stat
sv x s; wait $RP; clean

## runsv exit stops service and runsv [timeout=20]
export PATH="$PATH:$BB_LINKS" SVDIR="$PWD"
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 120 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
nm() { sed -E 's/[0-9]+s\b/Ns/g; s/\(pid [0-9]+\)/(pid P)/g; s/pid [0-9]+/pid P/g'; }
mksvc() { mkdir -p "$1"; printf '#!/bin/sh\n%s\n' "$2" > "$1/run"; chmod +x "$1/run"; }
start() { runsv "$1" 2>>"$1.err" & RP=$!; wf "[ -p $1/supervise/ok ]"; }
fin() { kill $RP 2>/dev/null; wait $RP 2>/dev/null; }
clean() { rm -rf */supervise */log/supervise *.err; }
mksvc s 'echo start > out; exec sleep 30'
start s
wf "[ -s s/out ]"; sleep 0.2
sv x s; wait $RP; echo "rc=$?"; cat s/supervise/stat; clean

## runsv exits on SIGTERM [timeout=20]
export PATH="$PATH:$BB_LINKS" SVDIR="$PWD"
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 120 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
nm() { sed -E 's/[0-9]+s\b/Ns/g; s/\(pid [0-9]+\)/(pid P)/g; s/pid [0-9]+/pid P/g'; }
mksvc() { mkdir -p "$1"; printf '#!/bin/sh\n%s\n' "$2" > "$1/run"; chmod +x "$1/run"; }
start() { runsv "$1" 2>>"$1.err" & RP=$!; wf "[ -p $1/supervise/ok ]"; }
fin() { kill $RP 2>/dev/null; wait $RP 2>/dev/null; }
clean() { rm -rf */supervise */log/supervise *.err; }
mksvc s 'echo start > out; exec sleep 30'
start s
wf "[ -s s/out ]"; sleep 0.2
kill -TERM $RP; wait $RP; echo "rc=$?"; cat s/supervise/stat; clean

## runsv custom control scripts [timeout=20]
export PATH="$PATH:$BB_LINKS" SVDIR="$PWD"
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 120 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
nm() { sed -E 's/[0-9]+s\b/Ns/g; s/\(pid [0-9]+\)/(pid P)/g; s/pid [0-9]+/pid P/g'; }
mksvc() { mkdir -p "$1"; printf '#!/bin/sh\n%s\n' "$2" > "$1/run"; chmod +x "$1/run"; }
start() { runsv "$1" 2>>"$1.err" & RP=$!; wf "[ -p $1/supervise/ok ]"; }
fin() { kill $RP 2>/dev/null; wait $RP 2>/dev/null; }
clean() { rm -rf */supervise */log/supervise *.err; }
mksvc s 'echo start > out; exec sleep 30'
mkdir s/control
for c in u d x h; do printf '#!/bin/sh\necho "custom %s" >> ../out\nexit 0\n' $c > s/control/$c; chmod +x s/control/$c; done
printf '#!/bin/sh\necho "custom t" >> ../out\nexit 1\n' > s/control/t; chmod +x s/control/t
start s
wf "[ -s s/out ]"; sleep 1.2
sv h s; sleep 0.3
sv d s; sleep 0.5
cat out; cat s/supervise/stat
sv x s; wait $RP; echo "rc=$?"; cat out; clean

## runsv custom control script failing falls back to the signal [timeout=20]
export PATH="$PATH:$BB_LINKS" SVDIR="$PWD"
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 120 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
nm() { sed -E 's/[0-9]+s\b/Ns/g; s/\(pid [0-9]+\)/(pid P)/g; s/pid [0-9]+/pid P/g'; }
mksvc() { mkdir -p "$1"; printf '#!/bin/sh\n%s\n' "$2" > "$1/run"; chmod +x "$1/run"; }
start() { runsv "$1" 2>>"$1.err" & RP=$!; wf "[ -p $1/supervise/ok ]"; }
fin() { kill $RP 2>/dev/null; wait $RP 2>/dev/null; }
clean() { rm -rf */supervise */log/supervise *.err; }
mksvc s 'trap "echo HUP >> out" HUP; echo start > out; while :; do sleep 0.05; done'
mkdir s/control
printf '#!/bin/sh\nexit 1\n' > s/control/h; chmod +x s/control/h
printf '#!/bin/sh\nexit 1\n' > s/control/t; chmod +x s/control/t
start s
wf "[ -s s/out ]"; sleep 1.2
sv h s; sleep 0.4; cat s/out
sv x s; wait $RP; clean

## runsv log service [timeout=20]
export PATH="$PATH:$BB_LINKS" SVDIR="$PWD"
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 120 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
nm() { sed -E 's/[0-9]+s\b/Ns/g; s/\(pid [0-9]+\)/(pid P)/g; s/pid [0-9]+/pid P/g'; }
mksvc() { mkdir -p "$1"; printf '#!/bin/sh\n%s\n' "$2" > "$1/run"; chmod +x "$1/run"; }
start() { runsv "$1" 2>>"$1.err" & RP=$!; wf "[ -p $1/supervise/ok ]"; }
fin() { kill $RP 2>/dev/null; wait $RP 2>/dev/null; }
clean() { rm -rf */supervise */log/supervise *.err; }
mkdir -p s/log; mksvc s 'echo hello; echo world; exec sleep 30'
printf '#!/bin/sh\nexec cat > ../out\n' > s/log/run; chmod +x s/log/run
start s
wf "[ -s s/out ]"; sleep 0.3
cat s/out; ls s/log/supervise; cat s/supervise/stat s/log/supervise/stat
sv status s | nm
sv x s; wait $RP; echo "rc=$?"; clean

## runsv log down file [timeout=20]
export PATH="$PATH:$BB_LINKS" SVDIR="$PWD"
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 120 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
nm() { sed -E 's/[0-9]+s\b/Ns/g; s/\(pid [0-9]+\)/(pid P)/g; s/pid [0-9]+/pid P/g'; }
mksvc() { mkdir -p "$1"; printf '#!/bin/sh\n%s\n' "$2" > "$1/run"; chmod +x "$1/run"; }
start() { runsv "$1" 2>>"$1.err" & RP=$!; wf "[ -p $1/supervise/ok ]"; }
fin() { kill $RP 2>/dev/null; wait $RP 2>/dev/null; }
clean() { rm -rf */supervise */log/supervise *.err; }
mkdir -p s/log; mksvc s 'echo hello; exec sleep 30'; : > s/log/down
printf '#!/bin/sh\nexec cat > ../out\n' > s/log/run; chmod +x s/log/run
start s
sleep 0.5
cat s/supervise/stat s/log/supervise/stat; ls s
sv status s | nm
sv x s; wait $RP; clean

## runsv log is not a directory [timeout=20]
export PATH="$PATH:$BB_LINKS" SVDIR="$PWD"
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 120 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
nm() { sed -E 's/[0-9]+s\b/Ns/g; s/\(pid [0-9]+\)/(pid P)/g; s/pid [0-9]+/pid P/g'; }
mksvc() { mkdir -p "$1"; printf '#!/bin/sh\n%s\n' "$2" > "$1/run"; chmod +x "$1/run"; }
start() { runsv "$1" 2>>"$1.err" & RP=$!; wf "[ -p $1/supervise/ok ]"; }
fin() { kill $RP 2>/dev/null; wait $RP 2>/dev/null; }
clean() { rm -rf */supervise */log/supervise *.err; }
mksvc s 'exec sleep 30'; : > s/log
start s
sleep 0.3
cat s.err | nm
sv x s; wait $RP; clean

## runsv missing run script [timeout=20]
export PATH="$PATH:$BB_LINKS" SVDIR="$PWD"
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 120 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
nm() { sed -E 's/[0-9]+s\b/Ns/g; s/\(pid [0-9]+\)/(pid P)/g; s/pid [0-9]+/pid P/g'; }
mksvc() { mkdir -p "$1"; printf '#!/bin/sh\n%s\n' "$2" > "$1/run"; chmod +x "$1/run"; }
start() { runsv "$1" 2>>"$1.err" & RP=$!; wf "[ -p $1/supervise/ok ]"; }
fin() { kill $RP 2>/dev/null; wait $RP 2>/dev/null; }
clean() { rm -rf */supervise */log/supervise *.err; }
mkdir s
runsv s 2>&1 & RP=$!
sleep 1.6; kill $RP; wait $RP; echo "rc=$?"
cat s/supervise/stat; rm -rf s/supervise

## runsv run not executable [timeout=20]
export PATH="$PATH:$BB_LINKS" SVDIR="$PWD"
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 120 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
nm() { sed -E 's/[0-9]+s\b/Ns/g; s/\(pid [0-9]+\)/(pid P)/g; s/pid [0-9]+/pid P/g'; }
mksvc() { mkdir -p "$1"; printf '#!/bin/sh\n%s\n' "$2" > "$1/run"; chmod +x "$1/run"; }
start() { runsv "$1" 2>>"$1.err" & RP=$!; wf "[ -p $1/supervise/ok ]"; }
fin() { kill $RP 2>/dev/null; wait $RP 2>/dev/null; }
clean() { rm -rf */supervise */log/supervise *.err; }
mkdir s; echo '#!/bin/sh' > s/run
runsv s 2>&1 & RP=$!
sleep 0.8; kill $RP; wait $RP; echo "rc=$?"
rm -rf s/supervise

## runsv supervise as a symlink [timeout=20]
export PATH="$PATH:$BB_LINKS" SVDIR="$PWD"
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 120 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
nm() { sed -E 's/[0-9]+s\b/Ns/g; s/\(pid [0-9]+\)/(pid P)/g; s/pid [0-9]+/pid P/g'; }
mksvc() { mkdir -p "$1"; printf '#!/bin/sh\n%s\n' "$2" > "$1/run"; chmod +x "$1/run"; }
start() { runsv "$1" 2>>"$1.err" & RP=$!; wf "[ -p $1/supervise/ok ]"; }
fin() { kill $RP 2>/dev/null; wait $RP 2>/dev/null; }
clean() { rm -rf */supervise */log/supervise *.err; }
mksvc s 'exec sleep 30'; ln -s ../elsewhere s/supervise
start s
ls -d elsewhere; ls elsewhere
sv x s; wait $RP; rm -rf elsewhere

## runsv status file format [timeout=20]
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
p=$(cat s/supervise/pid)
a=$(od -An -tx1 -j12 -N4 s/supervise/status | tr -d ' \n'); b=$(printf '%08x' $p | sed 's/\(..\)\(..\)\(..\)\(..\)/\4\3\2\1/'); [ "$a" = "$b" ] && echo pid-ok
od -An -tx1 -j16 -N4 s/supervise/status
od -An -tx1 -j0 -N2 s/supervise/status
sv p s; sleep 0.2; od -An -tx1 -j16 -N4 s/supervise/status
sv c s; sleep 0.2; od -An -tx1 -j16 -N4 s/supervise/status
sv d s; sleep 0.5; od -An -tx1 -j16 -N4 s/supervise/status
sv x s; wait $RP; clean

## runsv control fifo bad characters are ignored [timeout=20]
export PATH="$PATH:$BB_LINKS" SVDIR="$PWD"
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 120 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
nm() { sed -E 's/[0-9]+s\b/Ns/g; s/\(pid [0-9]+\)/(pid P)/g; s/pid [0-9]+/pid P/g'; }
mksvc() { mkdir -p "$1"; printf '#!/bin/sh\n%s\n' "$2" > "$1/run"; chmod +x "$1/run"; }
start() { runsv "$1" 2>>"$1.err" & RP=$!; wf "[ -p $1/supervise/ok ]"; }
fin() { kill $RP 2>/dev/null; wait $RP 2>/dev/null; }
clean() { rm -rf */supervise */log/supervise *.err; }
mksvc s 'echo start >> out; exec sleep 30'
start s
wf "[ -s s/out ]"
printf 'zzz' > s/supervise/control; sleep 0.3
cat s/supervise/stat
printf 'o' > s/supervise/control; sleep 0.3
cat s/supervise/stat
sv x s; wait $RP; clean

## runsv direct control fifo commands [timeout=20]
export PATH="$PATH:$BB_LINKS" SVDIR="$PWD"
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 120 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
nm() { sed -E 's/[0-9]+s\b/Ns/g; s/\(pid [0-9]+\)/(pid P)/g; s/pid [0-9]+/pid P/g'; }
mksvc() { mkdir -p "$1"; printf '#!/bin/sh\n%s\n' "$2" > "$1/run"; chmod +x "$1/run"; }
start() { runsv "$1" 2>>"$1.err" & RP=$!; wf "[ -p $1/supervise/ok ]"; }
fin() { kill $RP 2>/dev/null; wait $RP 2>/dev/null; }
clean() { rm -rf */supervise */log/supervise *.err; }
mksvc s 'echo start >> out; exec sleep 30'; : > s/down
start s
printf 'u' > s/supervise/control; wf "grep -q '^run' s/supervise/stat"; cat s/supervise/stat
printf 'p' > s/supervise/control; sleep 0.3; cat s/supervise/stat
printf 'c' > s/supervise/control; sleep 0.3; cat s/supervise/stat
printf 'd' > s/supervise/control; sleep 0.6; cat s/supervise/stat
printf 'x' > s/supervise/control; wait $RP; echo "rc=$?"; clean

## runsv TERM waits for a service that ignores TERM [timeout=30]
export PATH="$PATH:$BB_LINKS" SVDIR="$PWD"
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 120 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
nm() { sed -E 's/[0-9]+s\b/Ns/g; s/\(pid [0-9]+\)/(pid P)/g; s/pid [0-9]+/pid P/g'; }
mksvc() { mkdir -p "$1"; printf '#!/bin/sh\n%s\n' "$2" > "$1/run"; chmod +x "$1/run"; }
start() { runsv "$1" 2>>"$1.err" & RP=$!; wf "[ -p $1/supervise/ok ]"; }
fin() { kill $RP 2>/dev/null; wait $RP 2>/dev/null; }
clean() { rm -rf */supervise */log/supervise *.err; }
mksvc s 'trap "" TERM; echo start > out; exec sleep 30'
start s
wf "[ -s s/out ]"; sleep 0.2
kill -TERM $RP; sleep 0.4
kill -0 $RP && echo "runsv still up"
cat s/supervise/stat; sv status s | nm
sv k s; wait $RP; echo "rc=$?"; cat s/supervise/stat; clean

## runsv TERM stops the service and the log service [timeout=30]
export PATH="$PATH:$BB_LINKS" SVDIR="$PWD"
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 120 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
nm() { sed -E 's/[0-9]+s\b/Ns/g; s/\(pid [0-9]+\)/(pid P)/g; s/pid [0-9]+/pid P/g'; }
mksvc() { mkdir -p "$1"; printf '#!/bin/sh\n%s\n' "$2" > "$1/run"; chmod +x "$1/run"; }
start() { runsv "$1" 2>>"$1.err" & RP=$!; wf "[ -p $1/supervise/ok ]"; }
fin() { kill $RP 2>/dev/null; wait $RP 2>/dev/null; }
clean() { rm -rf */supervise */log/supervise *.err; }
mkdir -p s/log; mksvc s 'echo hello; exec sleep 30'
printf '#!/bin/sh\nexec cat > ../out\n' > s/log/run; chmod +x s/log/run
start s
wf "[ -s s/out ]"; sleep 0.3
P=$(cat s/supervise/pid)
kill -TERM $RP; wait $RP; echo "rc=$?"
kill -0 $P 2>/dev/null && echo "service left running"
cat s/supervise/stat s/log/supervise/stat; cat s/out; clean

## runsv dies of HUP and USR1 like any C program, leaving the service [timeout=30]
export PATH="$PATH:$BB_LINKS" SVDIR="$PWD"
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 120 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
nm() { sed -E 's/[0-9]+s\b/Ns/g; s/\(pid [0-9]+\)/(pid P)/g; s/pid [0-9]+/pid P/g'; }
mksvc() { mkdir -p "$1"; printf '#!/bin/sh\n%s\n' "$2" > "$1/run"; chmod +x "$1/run"; }
start() { runsv "$1" 2>>"$1.err" & RP=$!; wf "[ -p $1/supervise/ok ]"; }
fin() { kill $RP 2>/dev/null; wait $RP 2>/dev/null; }
clean() { rm -rf */supervise */log/supervise *.err; }
mksvc s 'echo start > out; exec sleep 30'
start s
wf "[ -s s/out ]"; sleep 0.2
P=$(cat s/supervise/pid)
kill -HUP $RP; { wait $RP; } 2>/dev/null; echo "rc=$?"
kill -0 $P 2>/dev/null && echo "service left running"
cat s/supervise/stat; kill $P; clean
mksvc t 'echo start > out; exec sleep 30'
start t
wf "[ -s t/out ]"; sleep 0.2
P=$(cat t/supervise/pid)
kill -USR1 $RP; { wait $RP; } 2>/dev/null; echo "rc=$?"
kill $P; clean

## runsv reaps its service when it dies and keeps no zombie [timeout=30]
export PATH="$PATH:$BB_LINKS" SVDIR="$PWD"
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 120 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
nm() { sed -E 's/[0-9]+s\b/Ns/g; s/\(pid [0-9]+\)/(pid P)/g; s/pid [0-9]+/pid P/g'; }
mksvc() { mkdir -p "$1"; printf '#!/bin/sh\n%s\n' "$2" > "$1/run"; chmod +x "$1/run"; }
start() { runsv "$1" 2>>"$1.err" & RP=$!; wf "[ -p $1/supervise/ok ]"; }
fin() { kill $RP 2>/dev/null; wait $RP 2>/dev/null; }
clean() { rm -rf */supervise */log/supervise *.err; }
mksvc s 'echo start >> out; sleep 0.3'
start s
wf '[ -s s/out ]'; sleep 0.2
P=$(cat s/supervise/pid)
wf '[ "$(wc -l < s/out)" -ge 2 ]'
ps -o stat= -p $RP | cut -c1; ls /proc/$RP/task/*/children 2>/dev/null >/dev/null
for c in $(cat /proc/$RP/task/$RP/children); do grep -q '^State:.*Z' /proc/$c/status && echo "zombie $c"; done
sv x s; wait $RP; echo "rc=$?"; clean
