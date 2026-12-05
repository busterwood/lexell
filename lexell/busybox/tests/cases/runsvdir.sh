## runsvdir without arguments
export PATH="$PATH:$BB_LINKS" SVDIR="$PWD"
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 200 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
nm() { sed -E 's/[0-9]+s\b/Ns/g; s/\(pid [0-9]+\)/(pid P)/g; s/pid [0-9]+/pid P/g'; }
mksvc() { mkdir -p "$1"; printf '#!/bin/sh\n%s\n' "$2" > "$1/run"; chmod +x "$1/run"; }
clean() { rm -rf */supervise */log/supervise *.err; }
runsvdir; echo "rc=$?"

## runsvdir bad option
export PATH="$PATH:$BB_LINKS" SVDIR="$PWD"
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 200 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
nm() { sed -E 's/[0-9]+s\b/Ns/g; s/\(pid [0-9]+\)/(pid P)/g; s/pid [0-9]+/pid P/g'; }
mksvc() { mkdir -p "$1"; printf '#!/bin/sh\n%s\n' "$2" > "$1/run"; chmod +x "$1/run"; }
clean() { rm -rf */supervise */log/supervise *.err; }
runsvdir -x d; echo "rc=$?"

## runsvdir starts runsv for each service [timeout=30]
export PATH="$PATH:$BB_LINKS" SVDIR="$PWD"
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 200 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
nm() { sed -E 's/[0-9]+s\b/Ns/g; s/\(pid [0-9]+\)/(pid P)/g; s/pid [0-9]+/pid P/g'; }
mksvc() { mkdir -p "$1"; printf '#!/bin/sh\n%s\n' "$2" > "$1/run"; chmod +x "$1/run"; }
clean() { rm -rf */supervise */log/supervise *.err; }
mkdir d; mksvc d/a 'echo a >> ../../out; exec sleep 30'; mksvc d/b 'echo b >> ../../out; exec sleep 30'
mkdir d/.hidden; echo x > d/file
runsvdir d 2>err & RP=$!
wf '[ -s out ] && [ "$(wc -l < out)" -ge 2 ]'; sleep 0.3
sort out; sort out -o out; ls d; cat d/a/supervise/stat d/b/supervise/stat
kill -TERM $RP; wait $RP; echo "rc=$?"
sleep 0.5; cat err; rm -rf d/*/supervise err

## runsvdir SIGHUP stops the runsv and exits 111 [timeout=30]
export PATH="$PATH:$BB_LINKS" SVDIR="$PWD"
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 200 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
nm() { sed -E 's/[0-9]+s\b/Ns/g; s/\(pid [0-9]+\)/(pid P)/g; s/pid [0-9]+/pid P/g'; }
mksvc() { mkdir -p "$1"; printf '#!/bin/sh\n%s\n' "$2" > "$1/run"; chmod +x "$1/run"; }
clean() { rm -rf */supervise */log/supervise *.err; }
mkdir d; mksvc d/a 'echo a >> ../../out; exec sleep 30'
runsvdir d 2>err & RP=$!
wf "[ -s out ]"; sleep 0.3
kill -HUP $RP; wait $RP; echo "rc=$?"
sleep 0.8; cat d/a/supervise/stat; cat err; rm -rf d/*/supervise err

## runsvdir -s runs the script with the signal number [timeout=30]
export PATH="$PATH:$BB_LINKS" SVDIR="$PWD"
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 200 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
nm() { sed -E 's/[0-9]+s\b/Ns/g; s/\(pid [0-9]+\)/(pid P)/g; s/pid [0-9]+/pid P/g'; }
mksvc() { mkdir -p "$1"; printf '#!/bin/sh\n%s\n' "$2" > "$1/run"; chmod +x "$1/run"; }
clean() { rm -rf */supervise */log/supervise *.err; }
mkdir d; mksvc d/a 'exec sleep 30'
printf '#!/bin/sh\necho "script $1" >> ../out\n' > script; chmod +x script
runsvdir -s ./script d 2>err & RP=$!
wf "[ -p d/a/supervise/ok ]"; sleep 0.3
kill -TERM $RP; wait $RP; echo "rc=$?"
cat out; sleep 0.5; cat err; rm -rf d/*/supervise err

## runsvdir -s with SIGHUP [timeout=30]
export PATH="$PATH:$BB_LINKS" SVDIR="$PWD"
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 200 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
nm() { sed -E 's/[0-9]+s\b/Ns/g; s/\(pid [0-9]+\)/(pid P)/g; s/pid [0-9]+/pid P/g'; }
mksvc() { mkdir -p "$1"; printf '#!/bin/sh\n%s\n' "$2" > "$1/run"; chmod +x "$1/run"; }
clean() { rm -rf */supervise */log/supervise *.err; }
mkdir d; mksvc d/a 'exec sleep 30'
printf '#!/bin/sh\necho "script $1" >> ../out\n' > script; chmod +x script
runsvdir -s ./script d 2>err & RP=$!
wf "[ -p d/a/supervise/ok ]"; sleep 0.3
kill -HUP $RP; wait $RP; echo "rc=$?"
cat out; sleep 0.5; cat err; rm -rf d/*/supervise err

## runsvdir -s missing script [timeout=30]
export PATH="$PATH:$BB_LINKS" SVDIR="$PWD"
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 200 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
nm() { sed -E 's/[0-9]+s\b/Ns/g; s/\(pid [0-9]+\)/(pid P)/g; s/pid [0-9]+/pid P/g'; }
mksvc() { mkdir -p "$1"; printf '#!/bin/sh\n%s\n' "$2" > "$1/run"; chmod +x "$1/run"; }
clean() { rm -rf */supervise */log/supervise *.err; }
mkdir d
runsvdir -s ./noscript d 2>err & RP=$!
sleep 0.5
kill -TERM $RP; wait $RP; echo "rc=$?"
cat err

## runsvdir missing directory [timeout=30]
export PATH="$PATH:$BB_LINKS" SVDIR="$PWD"
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 200 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
nm() { sed -E 's/[0-9]+s\b/Ns/g; s/\(pid [0-9]+\)/(pid P)/g; s/pid [0-9]+/pid P/g'; }
mksvc() { mkdir -p "$1"; printf '#!/bin/sh\n%s\n' "$2" > "$1/run"; chmod +x "$1/run"; }
clean() { rm -rf */supervise */log/supervise *.err; }
runsvdir nodir 2>err & RP=$!
sleep 1.3
kill -TERM $RP; wait $RP; echo "rc=$?"
sort -u err

## runsvdir -P new session [timeout=30]
export PATH="$PATH:$BB_LINKS" SVDIR="$PWD"
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 200 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
nm() { sed -E 's/[0-9]+s\b/Ns/g; s/\(pid [0-9]+\)/(pid P)/g; s/pid [0-9]+/pid P/g'; }
mksvc() { mkdir -p "$1"; printf '#!/bin/sh\n%s\n' "$2" > "$1/run"; chmod +x "$1/run"; }
clean() { rm -rf */supervise */log/supervise *.err; }
mkdir d; mksvc d/a 'ps -o sid= -p $$ | tr -d " " > ../../sid; exec sleep 30'
runsvdir -P d >/dev/null 2>err </dev/null & RP=$!
wf "[ -s sid ]"; sleep 0.3
s=$(cat sid); [ "$s" != "$$" ] && echo "own session"; ps -o sid= -p $RP | tr -d ' ' | { read x; [ "$x" != "$s" ] && echo "differs from runsvdir"; }
kill -TERM $RP; wait $RP; echo "rc=$?"
SVDIR=$PWD/d sv x a; sleep 0.8; rm -rf d/*/supervise err sid

## runsvdir restarts a runsv that died [timeout=40]
export PATH="$PATH:$BB_LINKS" SVDIR="$PWD"
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 200 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
nm() { sed -E 's/[0-9]+s\b/Ns/g; s/\(pid [0-9]+\)/(pid P)/g; s/pid [0-9]+/pid P/g'; }
mksvc() { mkdir -p "$1"; printf '#!/bin/sh\n%s\n' "$2" > "$1/run"; chmod +x "$1/run"; }
clean() { rm -rf */supervise */log/supervise *.err; }
mkdir d; mksvc d/a 'echo run >> ../../out; exec sleep 30'
runsvdir d 2>err & RP=$!
wf "[ -s out ]"; sleep 0.3
pkill -KILL -f "^runsv a\$" ; sleep 0.3
pkill -KILL -P $RP -f "^runsv a\$"
wf "[ $(wc -l < out) -ge 2 ] || true"
sleep 2.5
wc -l < out
kill -TERM $RP; wait $RP; echo "rc=$?"
sleep 0.5; rm -rf d/*/supervise err

## runsvdir stops the runsv of a removed service [timeout=40]
export PATH="$PATH:$BB_LINKS" SVDIR="$PWD"
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 200 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
nm() { sed -E 's/[0-9]+s\b/Ns/g; s/\(pid [0-9]+\)/(pid P)/g; s/pid [0-9]+/pid P/g'; }
mksvc() { mkdir -p "$1"; printf '#!/bin/sh\n%s\n' "$2" > "$1/run"; chmod +x "$1/run"; }
clean() { rm -rf */supervise */log/supervise *.err; }
mkdir d; mksvc d/a 'echo run >> ../../out; exec sleep 30'; mksvc d/b 'echo run >> ../../out; exec sleep 30'
runsvdir d 2>err & RP=$!
wf "[ $(wc -l < out 2>/dev/null || echo 0) -ge 2 ]"; sleep 0.3
cat d/b/supervise/stat
sleep 1.1; mv d/b gone
sleep 6.5
cat gone/supervise/stat
kill -TERM $RP; wait $RP; echo "rc=$?"
sleep 0.5; rm -rf d/*/supervise gone/supervise err

## runsvdir new service directory is found [timeout=40]
export PATH="$PATH:$BB_LINKS" SVDIR="$PWD"
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 200 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
nm() { sed -E 's/[0-9]+s\b/Ns/g; s/\(pid [0-9]+\)/(pid P)/g; s/pid [0-9]+/pid P/g'; }
mksvc() { mkdir -p "$1"; printf '#!/bin/sh\n%s\n' "$2" > "$1/run"; chmod +x "$1/run"; }
clean() { rm -rf */supervise */log/supervise *.err; }
mkdir d; mksvc d/a 'echo a >> ../../out; exec sleep 30'
runsvdir d 2>err & RP=$!
wf "[ -s out ]"; sleep 1.2
mksvc d/b 'echo b >> ../../out; exec sleep 30'
sleep 6.5
sort out
kill -TERM $RP; wait $RP; echo "rc=$?"
sleep 0.5; rm -rf d/*/supervise err

## runsvdir symlinked service [timeout=30]
export PATH="$PATH:$BB_LINKS" SVDIR="$PWD"
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 200 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
nm() { sed -E 's/[0-9]+s\b/Ns/g; s/\(pid [0-9]+\)/(pid P)/g; s/pid [0-9]+/pid P/g'; }
mksvc() { mkdir -p "$1"; printf '#!/bin/sh\n%s\n' "$2" > "$1/run"; chmod +x "$1/run"; }
clean() { rm -rf */supervise */log/supervise *.err; }
mkdir d real; mksvc real/a 'echo a >> ../../out; exec sleep 30'; ln -s ../real/a d/a
runsvdir d 2>err & RP=$!
wf "[ -s out ]"; sleep 0.3
cat out; ls real/a/supervise | head -3
kill -TERM $RP; wait $RP; echo "rc=$?"
sleep 0.5; rm -rf real/*/supervise err

## runsvdir dies of USR2 and USR1 like any C program, leaving its runsv [timeout=30]
export PATH="$PATH:$BB_LINKS" SVDIR="$PWD"
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 200 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
mksvc() { mkdir -p "$1"; printf '#!/bin/sh\n%s\n' "$2" > "$1/run"; chmod +x "$1/run"; }
mkdir d; mksvc d/a 'echo a >> ../../out; exec sleep 30'
runsvdir d 2>err & RP=$!
wf "[ -s out ]"; sleep 0.3
kill -USR2 $RP; { wait $RP; } 2>/dev/null; echo "rc=$?"
sleep 0.3; cat d/a/supervise/stat; sv x d/a; sleep 0.8; rm -rf d/*/supervise err
mkdir e; mksvc e/b 'echo b >> ../../out2; exec sleep 30'
runsvdir e 2>err & RP=$!
wf "[ -s out2 ]"; sleep 0.3
kill -USR1 $RP; { wait $RP; } 2>/dev/null; echo "rc=$?"
sv x e/b; sleep 0.8; rm -rf e/*/supervise err
