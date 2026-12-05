## lsof shows the open files of a process
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
O=$(mktemp)
echo x > f; echo y > g
sleep 100 < f 3> g & p=$!; sleep 0.2
bb lsof > $O; grep '/sleep' $O | sed -E 's|/tmp/[^	]*/||; s/pipe:\[[0-9]+\]/pipe:[N]/' | sort; echo "rc=$?"
kill $p; wait 2>/dev/null
rm -f $O
EOS
## lsof shows tabs between four columns
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
O=$(mktemp)
bb lsof > $O; awk -F'\t' '{ print NF }' $O | sort -u
rm -f $O
EOS
## lsof does not list itself
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
O=$(mktemp)
bb lsof > $O; grep -c "$$" $O | head -1
rm -f $O
EOS
## lsof lists nothing for a process without descriptors
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
O=$(mktemp)
sleep 100 <&- >&- 2>&- & p=$!; sleep 0.2
bb lsof > $O; grep -c "^$p	" $O
kill $p; wait 2>/dev/null
rm -f $O
EOS
## lsof shows pipes and sockets
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
O=$(mktemp)
sleep 100 | sleep 100 & sleep 0.3
bb lsof > $O; grep '/sleep' $O | sed -E 's/[0-9]+\]/N]/' | sort | head -8
kill %1 2>/dev/null; wait 2>/dev/null
rm -f $O
EOS
## lsof shows a deleted file
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
O=$(mktemp)
echo x > f
sleep 100 < f & p=$!; sleep 0.2
rm f
bb lsof > $O; grep '/sleep' $O | sed -E 's|/tmp/[^	]*/||; s/pipe:\[[0-9]+\]/pipe:[N]/' | sort | head -3
kill $p; wait 2>/dev/null
rm -f $O
EOS
## lsof ignores arguments
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
O=$(mktemp)
bb lsof -x foo > $O; echo "rc=$?"; wc -l < $O | awk '{ print ($1 > 0) }'
rm -f $O
EOS
## lsof output starts with a pid
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
O=$(mktemp)
bb lsof > $O; awk -F'\t' '$1 !~ /^[0-9]+$/' $O | wc -l
rm -f $O
EOS
## lsof lists the descriptors of the shell
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
O=$(mktemp)
bb lsof > $O; awk -F'\t' -v p=$$ '$1 == p { print $3 }' $O | sort -n | head -3
rm -f $O
EOS
## lsof of a process with many descriptors
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
O=$(mktemp)
sleep 100 3<f 4<f 5<f 6<f 7<f 8<f 9<f & p=$!
echo x > f
sleep 0.2
bb lsof > $O; grep -c '/sleep' $O
kill $p; wait 2>/dev/null
rm -f $O
EOS
## lsof file descriptors are listed once per process
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
O=$(mktemp)
sleep 100 & p=$!; sleep 0.2
bb lsof > $O; grep -c "^$p	" $O
kill $p; wait 2>/dev/null
rm -f $O
EOS
