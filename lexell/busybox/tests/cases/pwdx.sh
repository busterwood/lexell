## pwdx of a process
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
sleep 1000 & p=$!; sleep 0.2
bb pwdx $p
kill $p; wait
EOS
## pwdx of this shell
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb pwdx $$
EOS
## pwdx with /proc/PID
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
sleep 1000 & p=$!; sleep 0.2
bb pwdx /proc/$p
kill $p; wait
EOS
## pwdx of several pids
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
mkdir d; (cd d; exec sleep 1000) & p=$!; sleep 0.2; sleep 1000 & q=$!
bb pwdx $p $q
kill $p $q; wait
EOS
## pwdx no such process
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb pwdx 99999; echo "rc=$?"
EOS
## pwdx stops at an invalid number
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
sleep 1000 & p=$!; sleep 0.2
bb pwdx $p abc $p; echo "rc=$?"
kill $p; wait
EOS
## pwdx with a bad number
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb pwdx 12abc; echo "rc=$?"; bb pwdx -1; echo "rc=$?"; bb pwdx ''; echo "rc=$?"
EOS
## pwdx without arguments
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb pwdx; echo "rc=$?"
EOS
## pwdx bad option
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb pwdx -x 1; echo "rc=$?"
EOS
## pwdx --help
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb pwdx --help; echo "rc=$?"
EOS
## pwdx /proc/ alone
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb pwdx /proc/; echo "rc=$?"
EOS
## pwdx of pid 1
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb pwdx 1; echo "rc=$?"
EOS
## pwdx of a process with a deleted cwd
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
mkdir gone; (cd gone; rmdir ../gone; exec sleep 1000) & p=$!; sleep 0.3
bb pwdx $p
kill $p; wait
EOS
## pwdx of a pid outside the namespace is not visible
bb pwdx 4194305; echo "rc=$?"
