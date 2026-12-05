## pmap shape
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
O=$(mktemp)
ln -s "$(command -v sleep)" uqa
setarch -R ./uqa 1000 & p=$!; sleep 0.3
bb pmap $p > $O; head -1 $O | sed -E 's/[0-9]+:/PID:/'; awk '{print NF, $2 ~ /^[0-9]+K$/, $3}' $O | sort | uniq -c | sed -E 's/^ +//' | tail -3
kill $p; wait
rm -f $O
EOS
## pmap prints the command line and total
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
O=$(mktemp)
ln -s "$(command -v sleep)" uqa
setarch -R ./uqa 1000 & p=$!; sleep 0.3
bb pmap $p > $O; head -1 $O | sed -E 's/^[0-9]+/PID/'; tail -1 $O | sed -E 's/[0-9]/N/g'
kill $p; wait
rm -f $O
EOS
## pmap -x header and total
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
O=$(mktemp)
ln -s "$(command -v sleep)" uqa
setarch -R ./uqa 1000 & p=$!; sleep 0.3
bb pmap -x $p > $O; sed -n 2p $O; tail -2 $O | sed -E 's/[0-9]/N/g'
kill $p; wait
rm -f $O
EOS
## pmap -q has no header and no total
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
O=$(mktemp)
ln -s "$(command -v sleep)" uqa
setarch -R ./uqa 1000 & p=$!; sleep 0.3
bb pmap -q $p > $O; head -1 $O | sed -E 's/^[0-9]+/PID/'; grep -c total $O
kill $p; wait
rm -f $O
EOS
## pmap -xq
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
O=$(mktemp)
ln -s "$(command -v sleep)" uqa
setarch -R ./uqa 1000 & p=$!; sleep 0.3
bb pmap -xq $p > $O; head -1 $O | sed -E 's/^[0-9]+/PID/'; grep -c -e total -e Address -e -- $O
kill $p; wait
rm -f $O
EOS
## pmap mappings names and modes
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
O=$(mktemp)
ln -s "$(command -v sleep)" uqa
setarch -R ./uqa 1000 & p=$!; sleep 0.3
bb pmap -x $p > $O; awk 'NR>2 && NF>=6 && $6 !~ /^(total)/ {print $6, $7}' $O | sed -E 's/^(.....)/\1/' | sort -u | grep -e '\[' | sort -u
kill $p; wait
rm -f $O
EOS
## pmap exact output without address randomization
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqa
setarch -R ./uqa 1000 & p=$!; sleep 0.3
bb pmap $p | sed -E 's/^[0-9]+/PID/' | cut -c1-60 | sed -E 's/[0-9a-f]{16}/ADDR/'
kill $p; wait
EOS
## pmap -x exact output without address randomization
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqa
setarch -R ./uqa 1000 & p=$!; sleep 0.3
bb pmap -x $p | sed -E 's/^[0-9]+/PID/' | awk '{ if ($1 == "total") $4 = "P"; else if (NF >= 6) $3 = "P"; print }' | cut -c1-70
kill $p; wait
EOS
## pmap of several pids
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqa
setarch -R ./uqa 1000 & p=$!; setarch -R ./uqa 2000 & q=$!; sleep 0.3
bb pmap -q $p $q | sed -E 's/^[0-9]+/PID/' | grep PID
kill $p $q; wait
EOS
## pmap of a missing process
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb pmap 99999999; echo "rc=$?"
EOS
## pmap continues after a failure and returns 42
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqa
setarch -R ./uqa 1000 & p=$!; sleep 0.3
bb pmap 99999999 $p 2>&1 | sed -E 's/^[0-9]+/PID/' | head -1; echo "rc=${PIPESTATUS[0]}"
kill $p; wait
EOS
## pmap without arguments
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb pmap; echo "rc=$?"
EOS
## pmap bad pid
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb pmap abc; echo "rc=$?"; bb pmap -1; echo "rc=$?"; bb pmap ''; echo "rc=$?"
EOS
## pmap bad option
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb pmap -z 1; echo "rc=$?"
EOS
## pmap --help
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb pmap --help; echo "rc=$?"
EOS
## pmap of a process that does not allow reading smaps (pid 1 of the host)
bb pmap -q 1 2>&1 | head -1 | sed -E 's/^1:.*/1: CMD/'; echo "rc=${PIPESTATUS[0]}"
## pmap of a zombie
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
sh -c 'sleep 0 & echo $! > zpid; exec sleep 30' & p=$!; sleep 0.5
bb pmap $(cat zpid); echo "rc=$?"
bb pmap -x $(cat zpid); echo "rc=$?"
rm -f zpid
kill $p; wait
EOS
## pmap with a very long command line
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqa
setarch -R ./uqa 1000 $(seq 1 300 | tr '\n' ' ') & p=$!; sleep 0.3
bb pmap -q $p | head -1 | wc -c
kill $p; wait
EOS
## pmap names with spaces and other characters
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
mkdir 'dir with  spaces'; ln -s "$(command -v sleep)" 'dir with  spaces/uqs'
setarch -R './dir with  spaces/uqs' 1000 & p=$!; sleep 0.3
bb pmap -q $p | sed -E 's/^[0-9]+/PID/' | head -1; bb pmap $p | grep -c 'dir with  spaces'
kill $p; wait
EOS
