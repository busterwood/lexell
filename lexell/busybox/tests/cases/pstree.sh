## pstree of the namespace
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
O=$(mktemp)
sleep 1000 & p=$!; sleep 0.3
bb pstree > $O; sed -E 's/pstree/PSTREE/' $O
kill $p; wait
rm -f $O
EOS
## pstree shows repeated children
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
O=$(mktemp)
for i in 1 2 3; do sleep 1000 & done; sleep 0.3
bb pstree > $O; sed -E 's/pstree/PSTREE/' $O
kill $(jobs -p); wait
rm -f $O
EOS
## pstree -p shows pids and does not merge
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
O=$(mktemp)
for i in 1 2 3; do sleep 1000 & done; sleep 0.3
bb pstree -p > $O; sed -E 's/\([0-9]+\)/(N)/g' $O | sed -E 's/pstree/PSTREE/'
kill $(jobs -p); wait
rm -f $O
EOS
## pstree sorts children by name
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
O=$(mktemp)
ln -s "$(command -v sleep)" uqb; ln -s "$(command -v sleep)" uqa; ln -s "$(command -v sleep)" uqc
./uqc 1000 & ./uqa 1000 & ./uqb 1000 & ./uqa 1000 & sleep 0.3
bb pstree > $O; sed -E 's/pstree/PSTREE/' $O
kill $(jobs -p); wait
rm -f $O
EOS
## pstree nested processes
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
O=$(mktemp)
(sleep 1000 & sleep 1000 & wait) & (sleep 1000 & wait) & sleep 0.3
bb pstree > $O; sed -E 's/pstree/PSTREE/' $O
kill $(jobs -p); wait
rm -f $O
EOS
## pstree merges identical subtrees
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
O=$(mktemp)
(sleep 1000 & wait) & (sleep 1000 & wait) & (sleep 1000 & wait) & sleep 0.3
bb pstree > $O; sed -E 's/pstree/PSTREE/' $O
bb pstree -p > $O; sed -E 's/\([0-9]+\)/(N)/g' $O | sed -E 's/pstree/PSTREE/'
kill $(jobs -p); wait
rm -f $O
EOS
## pstree with a pid
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
O=$(mktemp)
(sleep 1000 & sleep 1000 & wait) & p=$!; sleep 0.3
bb pstree $p; bb pstree -p $p > $O; sed -E 's/\([0-9]+\)/(N)/g' $O
kill $(jobs -p); wait
rm -f $O
EOS
## pstree with pid 1
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
O=$(mktemp)
sleep 1000 & sleep 0.3
bb pstree 1 > $O; sed -E 's/pstree/PSTREE/' $O
kill $(jobs -p); wait
rm -f $O
EOS
## pstree with pid 0 shows the root placeholder
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
O=$(mktemp)
sleep 1000 & sleep 0.3
bb pstree 0 > $O; sed -E 's/pstree/PSTREE/' $O
kill $(jobs -p); wait
rm -f $O
EOS
## pstree with an unknown pid
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb pstree 99999; echo "rc=$?"
EOS
## pstree with a pid that is not a number
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb pstree 12abc; echo "rc=$?"
EOS
## pstree with an unknown user
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb pstree nosuchuserxyz; echo "rc=$?"
EOS
## pstree with root as user
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
O=$(mktemp)
sleep 1000 & sleep 0.3
bb pstree root > $O; sed -E 's/pstree/PSTREE/' $O
kill $(jobs -p); wait
rm -f $O
EOS
## pstree with a negative pid
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb pstree -- -5; echo "rc=$?"
EOS
## pstree with two operands
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb pstree 1 2; echo "rc=$?"
EOS
## pstree bad option
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb pstree -x; echo "rc=$?"
EOS
## pstree --help
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb pstree --help; echo "rc=$?"
EOS
## pstree -p -p
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
O=$(mktemp)
sleep 1000 & sleep 0.3
bb pstree -p -p > $O; sed -E 's/\([0-9]+\)/(N)/g' $O | sed -E 's/pstree/PSTREE/'
kill $(jobs -p); wait
rm -f $O
EOS
## pstree names with a backslash
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
O=$(mktemp)
ln -s "$(command -v sleep)" 'uq\back'
'./uq\back' 1000 & sleep 0.3
bb pstree > $O; sed -E 's/pstree/PSTREE/' $O
kill $(jobs -p); wait
rm -f $O
EOS
## pstree names with control characters and non ASCII
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
O=$(mktemp)
ln -s "$(command -v sleep)" "$(printf 'uq\001\033x\303\251')"
"./$(printf 'uq\001\033x\303\251')" 1000 & sleep 0.3
bb pstree > $O; sed -E 's/pstree/PSTREE/' $O
kill $(jobs -p); wait
rm -f $O
EOS
## pstree truncates long lines at the terminal width
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
O=$(mktemp)
ln -s "$(command -v sleep)" uqlongnamedproc
for i in 1 2 3 4 5 6 7 8; do ln -s "$(command -v bash)" "uqdeepbash$i"; done
./uqdeepbash1 -c './uqdeepbash2 -c "./uqdeepbash3 -c \"./uqdeepbash4 -c \\\"./uqdeepbash5 -c \\\\\\\"./uqdeepbash6 -c \\\\\\\\\\\\\\\"./uqlongnamedproc 1000\\\\\\\\\\\\\\\" \\\\\\\" \\\"\" "' &
sleep 0.5
bb pstree > $O; sed -E 's/pstree/PSTREE/' $O
bb pstree -p > $O; sed -E 's/\([0-9]+\)/(N)/g' $O | sed -E 's/pstree/PSTREE/'
kill $(jobs -p); wait
rm -f $O
EOS
## pstree threads
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
O=$(mktemp)
cat > thr.py <<'PY'
import threading, time
for i in range(3):
    threading.Thread(target=time.sleep, args=(1000,), daemon=True).start()
time.sleep(1000)
PY
python3 thr.py & p=$!; sleep 0.5
bb pstree > $O; sed -E 's/pstree/PSTREE/' $O
bb pstree -p $p > $O; sed -E 's/\([0-9]+\)/(N)/g' $O
kill $p; wait
rm -f $O
EOS
## pstree zombie
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
O=$(mktemp)
sh -c 'sleep 0 & exec sleep 30' & p=$!; sleep 0.5
bb pstree > $O; sed -E 's/pstree/PSTREE/' $O
kill $p; wait
rm -f $O
EOS
## pstree long output beyond the width with many siblings
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
O=$(mktemp)
for i in $(seq 1 12); do ln -s "$(command -v sleep)" "uqsib$i"; ./uqsib$i 1000 & done; sleep 0.3
bb pstree > $O; sed -E 's/pstree/PSTREE/' $O
kill $(jobs -p); wait
rm -f $O
EOS
