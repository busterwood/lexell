## svlogd without arguments
export PATH="$PATH:$BB_LINKS"
show() { for f in $(ls "$1"); do case $f in @*) n=@T.${f##*.};; *) n=$f;; esac; printf '== %s %s %s\n' "$n" "$(stat -c %a "$1/$f")" "$(stat -c %s "$1/$f")"; case $f in lock|state|newstate) ;; *) cat "$1/$f";; esac; done; }
gen() { local i=0; while [ $i -lt $1 ]; do i=$((i+1)); echo "line number $i of the test"; done; }
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 200 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
svlogd; echo "rc=$?"

## svlogd bad option
export PATH="$PATH:$BB_LINKS"
show() { for f in $(ls "$1"); do case $f in @*) n=@T.${f##*.};; *) n=$f;; esac; printf '== %s %s %s\n' "$n" "$(stat -c %a "$1/$f")" "$(stat -c %s "$1/$f")"; case $f in lock|state|newstate) ;; *) cat "$1/$f";; esac; done; }
gen() { local i=0; while [ $i -lt $1 ]; do i=$((i+1)); echo "line number $i of the test"; done; }
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 200 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
svlogd -x l; echo "rc=$?"

## svlogd missing log directory
export PATH="$PATH:$BB_LINKS"
show() { for f in $(ls "$1"); do case $f in @*) n=@T.${f##*.};; *) n=$f;; esac; printf '== %s %s %s\n' "$n" "$(stat -c %a "$1/$f")" "$(stat -c %s "$1/$f")"; case $f in lock|state|newstate) ;; *) cat "$1/$f";; esac; done; }
gen() { local i=0; while [ $i -lt $1 ]; do i=$((i+1)); echo "line number $i of the test"; done; }
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 200 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
echo hi | svlogd nolog; echo "rc=$?"
echo hi | svlogd nolog nolog2; echo "rc=$?"

## svlogd writes stdin to current
export PATH="$PATH:$BB_LINKS"
show() { for f in $(ls "$1"); do case $f in @*) n=@T.${f##*.};; *) n=$f;; esac; printf '== %s %s %s\n' "$n" "$(stat -c %a "$1/$f")" "$(stat -c %s "$1/$f")"; case $f in lock|state|newstate) ;; *) cat "$1/$f";; esac; done; }
gen() { local i=0; while [ $i -lt $1 ]; do i=$((i+1)); echo "line number $i of the test"; done; }
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 200 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
mkdir l
gen 5 | svlogd l; echo "rc=$?"
show l; rm -rf l

## svlogd line without final newline
export PATH="$PATH:$BB_LINKS"
show() { for f in $(ls "$1"); do case $f in @*) n=@T.${f##*.};; *) n=$f;; esac; printf '== %s %s %s\n' "$n" "$(stat -c %a "$1/$f")" "$(stat -c %s "$1/$f")"; case $f in lock|state|newstate) ;; *) cat "$1/$f";; esac; done; }
gen() { local i=0; while [ $i -lt $1 ]; do i=$((i+1)); echo "line number $i of the test"; done; }
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 200 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
mkdir l
printf 'abc\ndef' | svlogd l; echo "rc=$?"
show l; rm -rf l

## svlogd empty input
export PATH="$PATH:$BB_LINKS"
show() { for f in $(ls "$1"); do case $f in @*) n=@T.${f##*.};; *) n=$f;; esac; printf '== %s %s %s\n' "$n" "$(stat -c %a "$1/$f")" "$(stat -c %s "$1/$f")"; case $f in lock|state|newstate) ;; *) cat "$1/$f";; esac; done; }
gen() { local i=0; while [ $i -lt $1 ]; do i=$((i+1)); echo "line number $i of the test"; done; }
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 200 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
mkdir l
svlogd l </dev/null; echo "rc=$?"
show l; rm -rf l

## svlogd appends to an existing current
export PATH="$PATH:$BB_LINKS"
show() { for f in $(ls "$1"); do case $f in @*) n=@T.${f##*.};; *) n=$f;; esac; printf '== %s %s %s\n' "$n" "$(stat -c %a "$1/$f")" "$(stat -c %s "$1/$f")"; case $f in lock|state|newstate) ;; *) cat "$1/$f";; esac; done; }
gen() { local i=0; while [ $i -lt $1 ]; do i=$((i+1)); echo "line number $i of the test"; done; }
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 200 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
mkdir l; printf 'old\n' > l/current; chmod 644 l/current
echo new | svlogd l; echo "rc=$?"
show l; rm -rf l

## svlogd existing current with exec bit is appended
export PATH="$PATH:$BB_LINKS"
show() { for f in $(ls "$1"); do case $f in @*) n=@T.${f##*.};; *) n=$f;; esac; printf '== %s %s %s\n' "$n" "$(stat -c %a "$1/$f")" "$(stat -c %s "$1/$f")"; case $f in lock|state|newstate) ;; *) cat "$1/$f";; esac; done; }
gen() { local i=0; while [ $i -lt $1 ]; do i=$((i+1)); echo "line number $i of the test"; done; }
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 200 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
mkdir l; printf 'old\n' > l/current; chmod 744 l/current
echo new | svlogd l; echo "rc=$?"
show l; rm -rf l

## svlogd existing current without exec bit is saved
export PATH="$PATH:$BB_LINKS"
show() { for f in $(ls "$1"); do case $f in @*) n=@T.${f##*.};; *) n=$f;; esac; printf '== %s %s %s\n' "$n" "$(stat -c %a "$1/$f")" "$(stat -c %s "$1/$f")"; case $f in lock|state|newstate) ;; *) cat "$1/$f";; esac; done; }
gen() { local i=0; while [ $i -lt $1 ]; do i=$((i+1)); echo "line number $i of the test"; done; }
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 200 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
mkdir l; printf 'old\n' > l/current; chmod 644 l/current
echo new | svlogd -v l 2>&1 | sed -E 's/@[0-9a-f]{24}\.[su]/@T/'; echo "rc=$?"
show l; rm -rf l

## svlogd rotates at the configured size
export PATH="$PATH:$BB_LINKS"
show() { for f in $(ls "$1"); do case $f in @*) n=@T.${f##*.};; *) n=$f;; esac; printf '== %s %s %s\n' "$n" "$(stat -c %a "$1/$f")" "$(stat -c %s "$1/$f")"; case $f in lock|state|newstate) ;; *) cat "$1/$f";; esac; done; }
gen() { local i=0; while [ $i -lt $1 ]; do i=$((i+1)); echo "line number $i of the test"; done; }
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 200 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
mkdir l; printf 's300\nn100\n' > l/config
gen 30 | svlogd l; echo "rc=$?"
show l | sed 's/^line number \([0-9]*\) of.*/L\1/' | head -80; rm -rf l

## svlogd n keeps this many old files
export PATH="$PATH:$BB_LINKS"
show() { for f in $(ls "$1"); do case $f in @*) n=@T.${f##*.};; *) n=$f;; esac; printf '== %s %s %s\n' "$n" "$(stat -c %a "$1/$f")" "$(stat -c %s "$1/$f")"; case $f in lock|state|newstate) ;; *) cat "$1/$f";; esac; done; }
gen() { local i=0; while [ $i -lt $1 ]; do i=$((i+1)); echo "line number $i of the test"; done; }
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 200 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
mkdir l; printf 's100\nn2\n' > l/config
gen 30 | svlogd l; echo "rc=$?"
ls l | sed -E 's/@[0-9a-f]{24}/@T/'; wc -c l/current; rm -rf l

## svlogd n0 keeps everything
export PATH="$PATH:$BB_LINKS"
show() { for f in $(ls "$1"); do case $f in @*) n=@T.${f##*.};; *) n=$f;; esac; printf '== %s %s %s\n' "$n" "$(stat -c %a "$1/$f")" "$(stat -c %s "$1/$f")"; case $f in lock|state|newstate) ;; *) cat "$1/$f";; esac; done; }
gen() { local i=0; while [ $i -lt $1 ]; do i=$((i+1)); echo "line number $i of the test"; done; }
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 200 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
mkdir l; printf 's100\nn0\n' > l/config
gen 30 | svlogd l; echo "rc=$?"
ls l | sed -E 's/@[0-9a-f]{24}/@T/' | sort | uniq -c; rm -rf l

## svlogd s0 never rotates
export PATH="$PATH:$BB_LINKS"
show() { for f in $(ls "$1"); do case $f in @*) n=@T.${f##*.};; *) n=$f;; esac; printf '== %s %s %s\n' "$n" "$(stat -c %a "$1/$f")" "$(stat -c %s "$1/$f")"; case $f in lock|state|newstate) ;; *) cat "$1/$f";; esac; done; }
gen() { local i=0; while [ $i -lt $1 ]; do i=$((i+1)); echo "line number $i of the test"; done; }
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 200 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
mkdir l; printf 's0\n' > l/config
gen 100 | svlogd l; echo "rc=$?"
ls l; wc -c l/current; rm -rf l

## svlogd size suffixes
export PATH="$PATH:$BB_LINKS"
show() { for f in $(ls "$1"); do case $f in @*) n=@T.${f##*.};; *) n=$f;; esac; printf '== %s %s %s\n' "$n" "$(stat -c %a "$1/$f")" "$(stat -c %s "$1/$f")"; case $f in lock|state|newstate) ;; *) cat "$1/$f";; esac; done; }
gen() { local i=0; while [ $i -lt $1 ]; do i=$((i+1)); echo "line number $i of the test"; done; }
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 200 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
mkdir l; printf 's1k\n' > l/config
gen 100 | svlogd -v l 2>&1 | grep -c rename; rm -rf l
mkdir l; printf 's1m\n' > l/config
gen 100 | svlogd -v l 2>&1 | grep -c rename; rm -rf l
mkdir l; printf 'sx\n' > l/config
echo hi | svlogd l; echo "rc=$?"; rm -rf l

## svlogd bad config numbers
export PATH="$PATH:$BB_LINKS"
show() { for f in $(ls "$1"); do case $f in @*) n=@T.${f##*.};; *) n=$f;; esac; printf '== %s %s %s\n' "$n" "$(stat -c %a "$1/$f")" "$(stat -c %s "$1/$f")"; case $f in lock|state|newstate) ;; *) cat "$1/$f";; esac; done; }
gen() { local i=0; while [ $i -lt $1 ]; do i=$((i+1)); echo "line number $i of the test"; done; }
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 200 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
mkdir l; printf 'nx\n' > l/config
echo hi | svlogd l; echo "rc=$?"; rm -rf l
mkdir l; printf 'N-1\n' > l/config
echo hi | svlogd l; echo "rc=$?"; rm -rf l
mkdir l; printf 'tq\n' > l/config
echo hi | svlogd l; echo "rc=$?"; rm -rf l

## svlogd config comments and unknown lines are ignored
export PATH="$PATH:$BB_LINKS"
show() { for f in $(ls "$1"); do case $f in @*) n=@T.${f##*.};; *) n=$f;; esac; printf '== %s %s %s\n' "$n" "$(stat -c %a "$1/$f")" "$(stat -c %s "$1/$f")"; case $f in lock|state|newstate) ;; *) cat "$1/$f";; esac; done; }
gen() { local i=0; while [ $i -lt $1 ]; do i=$((i+1)); echo "line number $i of the test"; done; }
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 200 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
mkdir l; printf '# comment\n\nxfoo\np prefix\nu1.2.3.4\nU1.2.3.4:5\ns200\n  s5\n' > l/config
gen 10 | svlogd l; echo "rc=$?"
ls l | sed -E 's/@[0-9a-f]{24}/@T/' | sort | uniq -c; rm -rf l

## svlogd config is read up to 127 bytes
export PATH="$PATH:$BB_LINKS"
show() { for f in $(ls "$1"); do case $f in @*) n=@T.${f##*.};; *) n=$f;; esac; printf '== %s %s %s\n' "$n" "$(stat -c %a "$1/$f")" "$(stat -c %s "$1/$f")"; case $f in lock|state|newstate) ;; *) cat "$1/$f";; esac; done; }
gen() { local i=0; while [ $i -lt $1 ]; do i=$((i+1)); echo "line number $i of the test"; done; }
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 200 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
mkdir l; { printf '#'; head -c 130 /dev/zero | tr '\0' 'x'; printf '\ns100\n'; } > l/config
gen 20 | svlogd l; echo "rc=$?"
ls l | sed -E 's/@[0-9a-f]{24}/@T/' | sort | uniq -c; rm -rf l

## svlogd select and deselect patterns
export PATH="$PATH:$BB_LINKS"
show() { for f in $(ls "$1"); do case $f in @*) n=@T.${f##*.};; *) n=$f;; esac; printf '== %s %s %s\n' "$n" "$(stat -c %a "$1/$f")" "$(stat -c %s "$1/$f")"; case $f in lock|state|newstate) ;; *) cat "$1/$f";; esac; done; }
gen() { local i=0; while [ $i -lt $1 ]; do i=$((i+1)); echo "line number $i of the test"; done; }
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 200 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
mkdir l; printf -- '-*3*\n+*13*\n' > l/config
gen 20 | svlogd l; echo "rc=$?"
cat l/current; rm -rf l

## svlogd pattern star and plus
export PATH="$PATH:$BB_LINKS"
show() { for f in $(ls "$1"); do case $f in @*) n=@T.${f##*.};; *) n=$f;; esac; printf '== %s %s %s\n' "$n" "$(stat -c %a "$1/$f")" "$(stat -c %s "$1/$f")"; case $f in lock|state|newstate) ;; *) cat "$1/$f";; esac; done; }
gen() { local i=0; while [ $i -lt $1 ]; do i=$((i+1)); echo "line number $i of the test"; done; }
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 200 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
mkdir l; printf -- '-line number 1*\n' > l/config
gen 12 | svlogd l; echo "rc=$?"; cat l/current; rm -rf l
mkdir l; printf -- '-line number ++1\n' > l/config
printf 'line number 11\nline number 1\nline number 111 x\n' | svlogd l; cat l/current; rm -rf l
mkdir l; printf -- '-*: *: pid *\n' > l/config
printf 'tcpsvd: info: pid 1977 from 10.4.1.14\nother\n' | svlogd l; cat l/current; rm -rf l
mkdir l; printf -- '-*pid*\n' > l/config
printf 'tcpsvd: info: pid 1977 from 10.4.1.14\nother\n' | svlogd l; cat l/current; rm -rf l

## svlogd e and E select lines for stderr
export PATH="$PATH:$BB_LINKS"
show() { for f in $(ls "$1"); do case $f in @*) n=@T.${f##*.};; *) n=$f;; esac; printf '== %s %s %s\n' "$n" "$(stat -c %a "$1/$f")" "$(stat -c %s "$1/$f")"; case $f in lock|state|newstate) ;; *) cat "$1/$f";; esac; done; }
gen() { local i=0; while [ $i -lt $1 ]; do i=$((i+1)); echo "line number $i of the test"; done; }
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 200 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
mkdir l; printf 'e*3*\nE*13*\n' > l/config
gen 20 | svlogd l 2>err; echo "rc=$?"
cat err; echo ---; cat l/current | wc -l; rm -rf l err

## svlogd e with deselect from the log
export PATH="$PATH:$BB_LINKS"
show() { for f in $(ls "$1"); do case $f in @*) n=@T.${f##*.};; *) n=$f;; esac; printf '== %s %s %s\n' "$n" "$(stat -c %a "$1/$f")" "$(stat -c %s "$1/$f")"; case $f in lock|state|newstate) ;; *) cat "$1/$f";; esac; done; }
gen() { local i=0; while [ $i -lt $1 ]; do i=$((i+1)); echo "line number $i of the test"; done; }
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 200 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
mkdir l; printf -- '-*\ne*5*\n' > l/config
gen 20 | svlogd l 2>err; echo "rc=$?"
cat err; echo ---; wc -c < l/current; rm -rf l err

## svlogd -t timestamps tai64n
export PATH="$PATH:$BB_LINKS"
show() { for f in $(ls "$1"); do case $f in @*) n=@T.${f##*.};; *) n=$f;; esac; printf '== %s %s %s\n' "$n" "$(stat -c %a "$1/$f")" "$(stat -c %s "$1/$f")"; case $f in lock|state|newstate) ;; *) cat "$1/$f";; esac; done; }
gen() { local i=0; while [ $i -lt $1 ]; do i=$((i+1)); echo "line number $i of the test"; done; }
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 200 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
mkdir l
gen 3 | svlogd -t l; echo "rc=$?"
sed -E 's/^@[0-9a-f]{24} /TAI /' l/current; rm -rf l

## svlogd -tt timestamps
export PATH="$PATH:$BB_LINKS"
show() { for f in $(ls "$1"); do case $f in @*) n=@T.${f##*.};; *) n=$f;; esac; printf '== %s %s %s\n' "$n" "$(stat -c %a "$1/$f")" "$(stat -c %s "$1/$f")"; case $f in lock|state|newstate) ;; *) cat "$1/$f";; esac; done; }
gen() { local i=0; while [ $i -lt $1 ]; do i=$((i+1)); echo "line number $i of the test"; done; }
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 200 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
mkdir l
gen 3 | svlogd -tt l; echo "rc=$?"
sed -E 's/^[0-9]{4}-[0-9]{2}-[0-9]{2}_[0-9]{2}:[0-9]{2}:[0-9]{2}\.[0-9]{5} /TS /' l/current; rm -rf l

## svlogd -ttt timestamps
export PATH="$PATH:$BB_LINKS"
show() { for f in $(ls "$1"); do case $f in @*) n=@T.${f##*.};; *) n=$f;; esac; printf '== %s %s %s\n' "$n" "$(stat -c %a "$1/$f")" "$(stat -c %s "$1/$f")"; case $f in lock|state|newstate) ;; *) cat "$1/$f";; esac; done; }
gen() { local i=0; while [ $i -lt $1 ]; do i=$((i+1)); echo "line number $i of the test"; done; }
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 200 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
mkdir l
gen 3 | svlogd -ttt l; echo "rc=$?"
sed -E 's/^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}\.[0-9]{5} /TS /' l/current; rm -rf l

## svlogd -tttt is like -ttt
export PATH="$PATH:$BB_LINKS"
show() { for f in $(ls "$1"); do case $f in @*) n=@T.${f##*.};; *) n=$f;; esac; printf '== %s %s %s\n' "$n" "$(stat -c %a "$1/$f")" "$(stat -c %s "$1/$f")"; case $f in lock|state|newstate) ;; *) cat "$1/$f";; esac; done; }
gen() { local i=0; while [ $i -lt $1 ]; do i=$((i+1)); echo "line number $i of the test"; done; }
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 200 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
mkdir l
gen 2 | svlogd -tttt l; echo "rc=$?"
sed -E 's/^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}\.[0-9]{5} /TS /' l/current; rm -rf l

## svlogd timestamp with long line
export PATH="$PATH:$BB_LINKS"
show() { for f in $(ls "$1"); do case $f in @*) n=@T.${f##*.};; *) n=$f;; esac; printf '== %s %s %s\n' "$n" "$(stat -c %a "$1/$f")" "$(stat -c %s "$1/$f")"; case $f in lock|state|newstate) ;; *) cat "$1/$f";; esac; done; }
gen() { local i=0; while [ $i -lt $1 ]; do i=$((i+1)); echo "line number $i of the test"; done; }
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 200 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
mkdir l
{ head -c 2000 /dev/zero | tr '\0' 'a'; echo; echo short; } | svlogd -tt l; echo "rc=$?"
sed -E 's/^[0-9]{4}-[0-9]{2}-[0-9]{2}_[0-9]{2}:[0-9]{2}:[0-9]{2}\.[0-9]{5} /TS /' l/current | cut -c1-20; wc -l < l/current; rm -rf l

## svlogd -r replaces unprintable characters
export PATH="$PATH:$BB_LINKS"
show() { for f in $(ls "$1"); do case $f in @*) n=@T.${f##*.};; *) n=$f;; esac; printf '== %s %s %s\n' "$n" "$(stat -c %a "$1/$f")" "$(stat -c %s "$1/$f")"; case $f in lock|state|newstate) ;; *) cat "$1/$f";; esac; done; }
gen() { local i=0; while [ $i -lt $1 ]; do i=$((i+1)); echo "line number $i of the test"; done; }
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 200 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
mkdir l
printf 'ab\001cd\377ef\tgh\n' | svlogd -r '?' l; echo "rc=$?"
cat l/current; rm -rf l

## svlogd -r needs one character
export PATH="$PATH:$BB_LINKS"
show() { for f in $(ls "$1"); do case $f in @*) n=@T.${f##*.};; *) n=$f;; esac; printf '== %s %s %s\n' "$n" "$(stat -c %a "$1/$f")" "$(stat -c %s "$1/$f")"; case $f in lock|state|newstate) ;; *) cat "$1/$f";; esac; done; }
gen() { local i=0; while [ $i -lt $1 ]; do i=$((i+1)); echo "line number $i of the test"; done; }
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 200 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
mkdir l
echo x | svlogd -r '' l; echo "rc=$?"
echo x | svlogd -r ab l; echo "rc=$?"
rm -rf l

## svlogd -R replaces the listed characters
export PATH="$PATH:$BB_LINKS"
show() { for f in $(ls "$1"); do case $f in @*) n=@T.${f##*.};; *) n=$f;; esac; printf '== %s %s %s\n' "$n" "$(stat -c %a "$1/$f")" "$(stat -c %s "$1/$f")"; case $f in lock|state|newstate) ;; *) cat "$1/$f";; esac; done; }
gen() { local i=0; while [ $i -lt $1 ]; do i=$((i+1)); echo "line number $i of the test"; done; }
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 200 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
mkdir l
printf 'a.b-c\n' | svlogd -R '.-' l; echo "rc=$?"
cat l/current; rm -rf l
mkdir l
printf 'a.b-c\001\n' | svlogd -r X -R '.' l; echo "rc=$?"
cat l/current; rm -rf l

## svlogd -l sets the maximum line length
export PATH="$PATH:$BB_LINKS"
show() { for f in $(ls "$1"); do case $f in @*) n=@T.${f##*.};; *) n=$f;; esac; printf '== %s %s %s\n' "$n" "$(stat -c %a "$1/$f")" "$(stat -c %s "$1/$f")"; case $f in lock|state|newstate) ;; *) cat "$1/$f";; esac; done; }
gen() { local i=0; while [ $i -lt $1 ]; do i=$((i+1)); echo "line number $i of the test"; done; }
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 200 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
mkdir l
{ head -c 600 /dev/zero | tr '\0' 'a'; echo; echo end; } | svlogd -l 256 l; echo "rc=$?"
wc -c l/current; cut -c1-5 l/current; rm -rf l
mkdir l
{ head -c 1500 /dev/zero | tr '\0' 'a'; echo; echo end; } | svlogd -l 0 l; echo "rc=$?"
wc -c l/current; rm -rf l

## svlogd -l bad value
export PATH="$PATH:$BB_LINKS"
show() { for f in $(ls "$1"); do case $f in @*) n=@T.${f##*.};; *) n=$f;; esac; printf '== %s %s %s\n' "$n" "$(stat -c %a "$1/$f")" "$(stat -c %s "$1/$f")"; case $f in lock|state|newstate) ;; *) cat "$1/$f";; esac; done; }
gen() { local i=0; while [ $i -lt $1 ]; do i=$((i+1)); echo "line number $i of the test"; done; }
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 200 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
mkdir l
echo x | svlogd -l 999 l; echo "rc=$?"
echo x | svlogd -l abc l; echo "rc=$?"
rm -rf l

## svlogd -b is accepted
export PATH="$PATH:$BB_LINKS"
show() { for f in $(ls "$1"); do case $f in @*) n=@T.${f##*.};; *) n=$f;; esac; printf '== %s %s %s\n' "$n" "$(stat -c %a "$1/$f")" "$(stat -c %s "$1/$f")"; case $f in lock|state|newstate) ;; *) cat "$1/$f";; esac; done; }
gen() { local i=0; while [ $i -lt $1 ]; do i=$((i+1)); echo "line number $i of the test"; done; }
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 200 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
mkdir l
echo x | svlogd -b 2048 l; echo "rc=$?"
cat l/current
echo x | svlogd -b abc l; echo "rc=$?"
rm -rf l

## svlogd very long line is split at the buffer size
export PATH="$PATH:$BB_LINKS"
show() { for f in $(ls "$1"); do case $f in @*) n=@T.${f##*.};; *) n=$f;; esac; printf '== %s %s %s\n' "$n" "$(stat -c %a "$1/$f")" "$(stat -c %s "$1/$f")"; case $f in lock|state|newstate) ;; *) cat "$1/$f";; esac; done; }
gen() { local i=0; while [ $i -lt $1 ]; do i=$((i+1)); echo "line number $i of the test"; done; }
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 200 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
mkdir l
{ head -c 5000 /dev/zero | tr '\0' 'a'; echo; echo end; } | svlogd l; echo "rc=$?"
wc -lc < l/current; tail -c 5 l/current; rm -rf l

## svlogd binary input
export PATH="$PATH:$BB_LINKS"
show() { for f in $(ls "$1"); do case $f in @*) n=@T.${f##*.};; *) n=$f;; esac; printf '== %s %s %s\n' "$n" "$(stat -c %a "$1/$f")" "$(stat -c %s "$1/$f")"; case $f in lock|state|newstate) ;; *) cat "$1/$f";; esac; done; }
gen() { local i=0; while [ $i -lt $1 ]; do i=$((i+1)); echo "line number $i of the test"; done; }
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 200 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
mkdir l
printf 'a\000b\nc\377d\n\n\n' | svlogd l; echo "rc=$?"
od -c l/current | head; rm -rf l

## svlogd several directories
export PATH="$PATH:$BB_LINKS"
show() { for f in $(ls "$1"); do case $f in @*) n=@T.${f##*.};; *) n=$f;; esac; printf '== %s %s %s\n' "$n" "$(stat -c %a "$1/$f")" "$(stat -c %s "$1/$f")"; case $f in lock|state|newstate) ;; *) cat "$1/$f";; esac; done; }
gen() { local i=0; while [ $i -lt $1 ]; do i=$((i+1)); echo "line number $i of the test"; done; }
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 200 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
mkdir l1 l2 l3; printf -- '-*5*\n' > l2/config
gen 10 | svlogd l1 l2 l3; echo "rc=$?"
wc -l l1/current l2/current l3/current; rm -rf l1 l2 l3

## svlogd one bad directory among good ones
export PATH="$PATH:$BB_LINKS"
show() { for f in $(ls "$1"); do case $f in @*) n=@T.${f##*.};; *) n=$f;; esac; printf '== %s %s %s\n' "$n" "$(stat -c %a "$1/$f")" "$(stat -c %s "$1/$f")"; case $f in lock|state|newstate) ;; *) cat "$1/$f";; esac; done; }
gen() { local i=0; while [ $i -lt $1 ]; do i=$((i+1)); echo "line number $i of the test"; done; }
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 200 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
mkdir l1
gen 3 | svlogd l1 nodir 2>&1; echo "rc=$?"
wc -l < l1/current; rm -rf l1

## svlogd locked directory [timeout=20]
export PATH="$PATH:$BB_LINKS"
show() { for f in $(ls "$1"); do case $f in @*) n=@T.${f##*.};; *) n=$f;; esac; printf '== %s %s %s\n' "$n" "$(stat -c %a "$1/$f")" "$(stat -c %s "$1/$f")"; case $f in lock|state|newstate) ;; *) cat "$1/$f";; esac; done; }
gen() { local i=0; while [ $i -lt $1 ]; do i=$((i+1)); echo "line number $i of the test"; done; }
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 200 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
mkdir l
( sleep 2 | svlogd l ) & sleep 0.5
echo hi | svlogd l 2>&1; echo "rc=$?"
wait; rm -rf l

## svlogd -v messages
export PATH="$PATH:$BB_LINKS"
show() { for f in $(ls "$1"); do case $f in @*) n=@T.${f##*.};; *) n=$f;; esac; printf '== %s %s %s\n' "$n" "$(stat -c %a "$1/$f")" "$(stat -c %s "$1/$f")"; case $f in lock|state|newstate) ;; *) cat "$1/$f";; esac; done; }
gen() { local i=0; while [ $i -lt $1 ]; do i=$((i+1)); echo "line number $i of the test"; done; }
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 200 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
mkdir l; printf 's100\n' > l/config
gen 8 | svlogd -v l 2>&1 | sed -E 's/@[0-9a-f]{24}\.[su]/@T/'; rm -rf l

## svlogd -vv
export PATH="$PATH:$BB_LINKS"
show() { for f in $(ls "$1"); do case $f in @*) n=@T.${f##*.};; *) n=$f;; esac; printf '== %s %s %s\n' "$n" "$(stat -c %a "$1/$f")" "$(stat -c %s "$1/$f")"; case $f in lock|state|newstate) ;; *) cat "$1/$f";; esac; done; }
gen() { local i=0; while [ $i -lt $1 ]; do i=$((i+1)); echo "line number $i of the test"; done; }
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 200 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
mkdir l
gen 2 | svlogd -vv l 2>&1; rm -rf l

## svlogd processor runs on rotated files [timeout=20]
export PATH="$PATH:$BB_LINKS"
show() { for f in $(ls "$1"); do case $f in @*) n=@T.${f##*.};; *) n=$f;; esac; printf '== %s %s %s\n' "$n" "$(stat -c %a "$1/$f")" "$(stat -c %s "$1/$f")"; case $f in lock|state|newstate) ;; *) cat "$1/$f";; esac; done; }
gen() { local i=0; while [ $i -lt $1 ]; do i=$((i+1)); echo "line number $i of the test"; done; }
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 200 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
mkdir l; printf 's100\n!sed s/line/LINE/\n' > l/config
gen 12 | svlogd l; echo "rc=$?"
ls l | sed -E 's/@[0-9a-f]{24}/@T/' | sort | uniq -c
for f in $(ls l | grep '^@'); do cat l/$f; done | head -5; rm -rf l

## svlogd processor failing is retried [timeout=20]
export PATH="$PATH:$BB_LINKS"
show() { for f in $(ls "$1"); do case $f in @*) n=@T.${f##*.};; *) n=$f;; esac; printf '== %s %s %s\n' "$n" "$(stat -c %a "$1/$f")" "$(stat -c %s "$1/$f")"; case $f in lock|state|newstate) ;; *) cat "$1/$f";; esac; done; }
gen() { local i=0; while [ $i -lt $1 ]; do i=$((i+1)); echo "line number $i of the test"; done; }
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 200 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
mkdir l; printf 's100\n!exit 1\n' > l/config
gen 12 | svlogd l 2>&1 | sed -E 's/@[0-9a-f]{24}\.[su]/@T/'; echo "rc=$?"
ls l | sed -E 's/@[0-9a-f]{24}/@T/' | sort | uniq -c; rm -rf l

## svlogd processor with verbose [timeout=20]
export PATH="$PATH:$BB_LINKS"
show() { for f in $(ls "$1"); do case $f in @*) n=@T.${f##*.};; *) n=$f;; esac; printf '== %s %s %s\n' "$n" "$(stat -c %a "$1/$f")" "$(stat -c %s "$1/$f")"; case $f in lock|state|newstate) ;; *) cat "$1/$f";; esac; done; }
gen() { local i=0; while [ $i -lt $1 ]; do i=$((i+1)); echo "line number $i of the test"; done; }
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 200 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
mkdir l; printf 's100\n!cat\n' > l/config
gen 6 | svlogd -v l 2>&1 | sed -E 's/@[0-9a-f]{24}\.[stu]/@T/g'; echo "rc=$?"
ls l | sed -E 's/@[0-9a-f]{24}/@T/' | sort | uniq -c; rm -rf l

## svlogd leftover processor file is removed
export PATH="$PATH:$BB_LINKS"
show() { for f in $(ls "$1"); do case $f in @*) n=@T.${f##*.};; *) n=$f;; esac; printf '== %s %s %s\n' "$n" "$(stat -c %a "$1/$f")" "$(stat -c %s "$1/$f")"; case $f in lock|state|newstate) ;; *) cat "$1/$f";; esac; done; }
gen() { local i=0; while [ $i -lt $1 ]; do i=$((i+1)); echo "line number $i of the test"; done; }
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 200 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
mkdir l; printf 's100\n' > l/config
: > l/@40000000000000000000000t; printf 'x\n' > l/@40000000000000000000001s
gen 10 | svlogd l; echo "rc=$?"
ls l | sed -E 's/@[0-9a-f]{24}/@T/' | sort | uniq -c; rm -rf l

## svlogd SIGALRM rotates [timeout=20]
export PATH="$PATH:$BB_LINKS"
show() { for f in $(ls "$1"); do case $f in @*) n=@T.${f##*.};; *) n=$f;; esac; printf '== %s %s %s\n' "$n" "$(stat -c %a "$1/$f")" "$(stat -c %s "$1/$f")"; case $f in lock|state|newstate) ;; *) cat "$1/$f";; esac; done; }
gen() { local i=0; while [ $i -lt $1 ]; do i=$((i+1)); echo "line number $i of the test"; done; }
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 200 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
mkdir l
{ echo one; sleep 1; echo two; sleep 1; } | svlogd l & P=$!
sleep 0.4; pkill -ALRM -P $$ -x svlogd 2>/dev/null; pid=$(pgrep -f "svlogd l" -n); kill -ALRM $pid 2>/dev/null
wait $P; echo "rc=$?"
show l | sed -E '/^==/!b'; rm -rf l

## svlogd SIGTERM stops after the current line [timeout=20]
export PATH="$PATH:$BB_LINKS"
show() { for f in $(ls "$1"); do case $f in @*) n=@T.${f##*.};; *) n=$f;; esac; printf '== %s %s %s\n' "$n" "$(stat -c %a "$1/$f")" "$(stat -c %s "$1/$f")"; case $f in lock|state|newstate) ;; *) cat "$1/$f";; esac; done; }
gen() { local i=0; while [ $i -lt $1 ]; do i=$((i+1)); echo "line number $i of the test"; done; }
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 200 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
mkdir l
{ echo one; sleep 3; echo two; } | svlogd l & P=$!
sleep 0.5; kill -TERM $(pgrep -P $$ -x svlogd -n) 2>/dev/null
wait $P; echo "rc=$?"; cat l/current; rm -rf l

## svlogd SIGHUP rereads the config [timeout=20]
export PATH="$PATH:$BB_LINKS"
show() { for f in $(ls "$1"); do case $f in @*) n=@T.${f##*.};; *) n=$f;; esac; printf '== %s %s %s\n' "$n" "$(stat -c %a "$1/$f")" "$(stat -c %s "$1/$f")"; case $f in lock|state|newstate) ;; *) cat "$1/$f";; esac; done; }
gen() { local i=0; while [ $i -lt $1 ]; do i=$((i+1)); echo "line number $i of the test"; done; }
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 200 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
mkdir l
{ echo one; sleep 1; echo two; sleep 1; echo three; } | svlogd l & P=$!
sleep 0.4; printf -- '-*two*\n' > l/config; kill -HUP $(pgrep -P $$ -x svlogd -n) 2>/dev/null
wait $P; echo "rc=$?"; cat l/current; rm -rf l

## svlogd t rotates by age [timeout=20]
export PATH="$PATH:$BB_LINKS"
show() { for f in $(ls "$1"); do case $f in @*) n=@T.${f##*.};; *) n=$f;; esac; printf '== %s %s %s\n' "$n" "$(stat -c %a "$1/$f")" "$(stat -c %s "$1/$f")"; case $f in lock|state|newstate) ;; *) cat "$1/$f";; esac; done; }
gen() { local i=0; while [ $i -lt $1 ]; do i=$((i+1)); echo "line number $i of the test"; done; }
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 200 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
mkdir l; printf 't1\n' > l/config
{ echo one; sleep 1.4; echo two; sleep 1.4; echo three; } | svlogd l; echo "rc=$?"
ls l | sed -E 's/@[0-9a-f]{24}/@T/' | sort | uniq -c; rm -rf l

## svlogd unreadable config
export PATH="$PATH:$BB_LINKS"
show() { for f in $(ls "$1"); do case $f in @*) n=@T.${f##*.};; *) n=$f;; esac; printf '== %s %s %s\n' "$n" "$(stat -c %a "$1/$f")" "$(stat -c %s "$1/$f")"; case $f in lock|state|newstate) ;; *) cat "$1/$f";; esac; done; }
gen() { local i=0; while [ $i -lt $1 ]; do i=$((i+1)); echo "line number $i of the test"; done; }
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 200 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
mkdir l; echo 's10' > l/config; chmod 0 l/config
gen 3 | svlogd l 2>&1; echo "rc=$?"; wc -l < l/current; rm -rf l

## svlogd mode of files
export PATH="$PATH:$BB_LINKS"
show() { for f in $(ls "$1"); do case $f in @*) n=@T.${f##*.};; *) n=$f;; esac; printf '== %s %s %s\n' "$n" "$(stat -c %a "$1/$f")" "$(stat -c %s "$1/$f")"; case $f in lock|state|newstate) ;; *) cat "$1/$f";; esac; done; }
gen() { local i=0; while [ $i -lt $1 ]; do i=$((i+1)); echo "line number $i of the test"; done; }
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 200 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
mkdir l; printf 's50\n' > l/config
gen 6 | svlogd l; stat -c '%n %a' l/* | sed -E 's/@[0-9a-f]{24}/@T/' | sort; rm -rf l

## svlogd stdin is a directory
export PATH="$PATH:$BB_LINKS"
show() { for f in $(ls "$1"); do case $f in @*) n=@T.${f##*.};; *) n=$f;; esac; printf '== %s %s %s\n' "$n" "$(stat -c %a "$1/$f")" "$(stat -c %s "$1/$f")"; case $f in lock|state|newstate) ;; *) cat "$1/$f";; esac; done; }
gen() { local i=0; while [ $i -lt $1 ]; do i=$((i+1)); echo "line number $i of the test"; done; }
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 200 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
mkdir l
svlogd l < . 2>&1; echo "rc=$?"; rm -rf l

## svlogd log directory is a file
export PATH="$PATH:$BB_LINKS"
show() { for f in $(ls "$1"); do case $f in @*) n=@T.${f##*.};; *) n=$f;; esac; printf '== %s %s %s\n' "$n" "$(stat -c %a "$1/$f")" "$(stat -c %s "$1/$f")"; case $f in lock|state|newstate) ;; *) cat "$1/$f";; esac; done; }
gen() { local i=0; while [ $i -lt $1 ]; do i=$((i+1)); echo "line number $i of the test"; done; }
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 200 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
: > f; echo hi | svlogd f 2>&1; echo "rc=$?"

## svlogd -v reports the signals it receives [timeout=20]
export PATH="$PATH:$BB_LINKS"
show() { for f in $(ls "$1"); do case $f in @*) n=@T.${f##*.};; *) n=$f;; esac; printf '== %s %s %s\n' "$n" "$(stat -c %a "$1/$f")" "$(stat -c %s "$1/$f")"; case $f in lock|state|newstate) ;; *) cat "$1/$f";; esac; done; }
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 200 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
mkdir l
{ echo one; sleep 0.8; echo two; sleep 0.8; echo three; sleep 3; echo four; } | svlogd -v l 2>err & P=$!
sleep 0.4; kill -HUP $(pgrep -P $$ -x svlogd -n)
sleep 0.8; kill -ALRM $(pgrep -P $$ -x svlogd -n)
sleep 0.8; kill -TERM $(pgrep -P $$ -x svlogd -n)
wait $P; echo "rc=$?"; sed -E 's/@[0-9a-f]{24}/@T/' err; cat l/current; ls l | wc -l; rm -rf l err

## svlogd dies of USR2 and USR1 like any C program [timeout=20]
export PATH="$PATH:$BB_LINKS"
show() { for f in $(ls "$1"); do case $f in @*) n=@T.${f##*.};; *) n=$f;; esac; printf '== %s %s %s\n' "$n" "$(stat -c %a "$1/$f")" "$(stat -c %s "$1/$f")"; case $f in lock|state|newstate) ;; *) cat "$1/$f";; esac; done; }
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 200 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
mkdir l; mkdir m
{ echo one; sleep 3; } | svlogd l & P=$!
sleep 0.4; kill -USR2 $(pgrep -P $$ -x svlogd -n)
{ wait $P; } 2>/dev/null; echo "rc=$?"; cat l/current
{ echo one; sleep 3; } | svlogd m & P=$!
sleep 0.4; kill -USR1 $(pgrep -P $$ -x svlogd -n)
{ wait $P; } 2>/dev/null; echo "rc=$?"; cat m/current; rm -rf l m

## svlogd TERM while the processor runs [timeout=30]
export PATH="$PATH:$BB_LINKS"
show() { for f in $(ls "$1"); do case $f in @*) n=@T.${f##*.};; *) n=$f;; esac; printf '== %s %s %s\n' "$n" "$(stat -c %a "$1/$f")" "$(stat -c %s "$1/$f")"; case $f in lock|state|newstate) ;; *) cat "$1/$f";; esac; done; }
wf() { local i=0; until eval "$1"; do i=$((i+1)); [ $i -gt 200 ] && { echo "wf timeout: $1"; return 1; }; sleep 0.05; done; }
mkdir l; printf 's50\n!sleep 1; cat; echo done >> ../ran\n' > l/config
{ gen() { local i=0; while [ $i -lt $1 ]; do i=$((i+1)); echo "line number $i of the test"; done; }; gen 8; sleep 3; echo late; } | svlogd -v l 2>err & P=$!
sleep 0.6; kill -TERM $(pgrep -P $$ -x svlogd -n)
wait $P; echo "rc=$?"; sleep 1.5; cat err | sed -E 's/@[0-9a-f]{24}/@T/g'; cat ran 2>/dev/null; ls l | sed -E 's/@[0-9a-f]{24}/@T/g'; rm -rf l err ran
