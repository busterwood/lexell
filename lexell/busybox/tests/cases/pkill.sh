## pkill kills processes by name
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqa
./uqa 1000 & p=$!; ./uqa 1000 & q=$!; sleep 0.2
bb pkill uqa; echo "rc=$?"; wait $p; echo "p=$?"; wait $q; echo "q=$?"
EOS
## pkill no match returns 1
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb pkill nosuchprocess; echo "rc=$?"
EOS
## pkill without a pattern
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb pkill; echo "rc=$?"
EOS
## pkill -9
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqa
./uqa 1000 & p=$!; sleep 0.2
bb pkill -9 uqa; echo "rc=$?"; wait $p; echo "p=$?"
EOS
## pkill -KILL
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqa
./uqa 1000 & p=$!; sleep 0.2
bb pkill -KILL uqa; wait $p; echo "p=$?"
EOS
## pkill -SIGHUP
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqa
./uqa 1000 & p=$!; sleep 0.2
bb pkill -SIGHUP uqa; wait $p; echo "p=$?"
EOS
## pkill -usr1 lower case
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqa
./uqa 1000 & p=$!; sleep 0.2
bb pkill -usr1 uqa; wait $p; echo "p=$?"
EOS
## pkill -0 sends nothing
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqa
./uqa 1000 & p=$!; sleep 0.2
bb pkill -0 uqa; echo "rc=$?"; kill -0 $p && echo alive; kill $p; wait $p; echo "p=$?"
EOS
## pkill -e echoes
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqa
./uqa 1000 & p=$!; sleep 0.2
bb pkill -e uqa; echo "rc=$?"; wait $p; echo "p=$?"
EOS
## pkill -e -9 -f echoes the command
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqa
./uqa 1000 & p=$!; sleep 0.2
bb pkill -9 -e -f uqa; echo "rc=$?"; wait $p; echo "p=$?"
EOS
## pkill -ef echoes the first word only
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqa
./uqa 1000 & p=$!; sleep 0.2
bb pkill -ef 1000; wait $p; echo "p=$?"
EOS
## pkill -ea echoes the whole command line
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqa
./uqa 1000 & p=$!; sleep 0.2
bb pkill -efa 1000; wait $p; echo "p=$?"
EOS
## pkill -f
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqa
./uqa 7777 & p=$!; ./uqa 8888 & q=$!; sleep 0.2
bb pkill -f 7777; echo "rc=$?"; wait $p; echo "p=$?"; kill -0 $q && echo alive; kill $q; wait $q
EOS
## pkill -x
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqa
./uqa 1000 & p=$!; sleep 0.2
bb pkill -x uq; echo "rc=$?"; bb pkill -x uqa; echo "rc=$?"; wait $p; echo "p=$?"
EOS
## pkill -o kills the oldest
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqa
./uqa 1000 & p=$!; ./uqa 1000 & q=$!; sleep 0.2
bb pkill -o uqa; echo "rc=$?"; wait $p; echo "p=$?"; kill -0 $q && echo alive; kill $q; wait $q
EOS
## pkill -n kills the newest
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqa
./uqa 1000 & p=$!; ./uqa 1000 & q=$!; sleep 0.2
bb pkill -n uqa; echo "rc=$?"; wait $q; echo "q=$?"; kill -0 $p && echo alive; kill $p; wait $p
EOS
## pkill -ne echoes the newest
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqa
./uqa 1000 & p=$!; ./uqa 1000 & q=$!; sleep 0.2
bb pkill -ne uqa; wait $q; echo "q=$?"; kill $p; wait $p
EOS
## pkill -v kills everything else but the pattern
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
sleep 1000 & p=$!; sleep 1000 & q=$!; sleep 0.2
bb pkill -v -P $$ -9 -e nosuch; echo "rc=$?"; wait $p; echo "p=$?"; wait $q; echo "q=$?"
EOS
## pkill -u root
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqa
./uqa 1000 & p=$!; sleep 0.2
bb pkill -u root uqa; echo "rc=$?"; wait $p; echo "p=$?"
EOS
## pkill -u other user
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqa
./uqa 1000 & p=$!; sleep 0.2
bb pkill -u 1 uqa; echo "rc=$?"; kill $p; wait $p
EOS
## pkill -U
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqa
./uqa 1000 & p=$!; sleep 0.2
bb pkill -U 0 uqa; echo "rc=$?"; wait $p; echo "p=$?"
EOS
## pkill -P kills children of a pid
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqa
./uqa 1000 & p=$!; sleep 0.2
bb pkill -P $$ uqa; echo "rc=$?"; wait $p; echo "p=$?"
EOS
## pkill -s kills a session
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
setsid sleep 1000 & p=$!; sleep 1000 & q=$!; sleep 0.2
bb pkill -s $p; echo "rc=$?"; wait $p; echo "p=$?"; kill -0 $q && echo alive; kill $q; wait $q
EOS
## pkill -s 0 own session leaves the session alone for others
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
setsid sleep 1000 & p=$!; sleep 1000 & q=$!; sleep 0.2
bb pkill -s 0 sleep; echo "rc=$?"; wait $q; echo "q=$?"; kill -0 $p && echo alive; kill $p; wait $p
EOS
## pkill -SIGNAL with -f
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqa
./uqa 4321 & p=$!; sleep 0.2
bb pkill -HUP -f 4321; echo "rc=$?"; wait $p; echo "p=$?"
EOS
## pkill -HUP -x
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqa
./uqa 1000 & p=$!; sleep 0.2
bb pkill -HUP -x uqa; echo "rc=$?"; wait $p; echo "p=$?"
EOS
## pkill -9 alone
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb pkill -9; echo "rc=$?"
EOS
## pkill unknown signal word is an option error
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb pkill -FOO x; echo "rc=$?"
EOS
## pkill a signal number
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqa
./uqa 1000 & p=$!; sleep 0.2
bb pkill -2 uqa; echo "rc=$?"; wait $p; echo "p=$?"
EOS
## pkill -RTMIN+1
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqa
./uqa 1000 & p=$!; sleep 0.2
bb pkill -RTMIN+1 uqa; echo "rc=$?"; wait $p; echo "p=$?"
EOS
## pkill never kills itself
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb pkill pkill; echo "rc=$?"; bb pkill -f pkill; echo "rc=$?"
EOS
## pkill -l is accepted
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqa
./uqa 1000 & p=$!; sleep 0.2
bb pkill -l uqa; echo "rc=$?"; wait $p; echo "p=$?"
EOS
## pkill -a is accepted
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqa
./uqa 1000 & p=$!; sleep 0.2
bb pkill -a uqa; echo "rc=$?"; wait $p; echo "p=$?"
EOS
## pkill -9 -o -e
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqa
./uqa 1000 & p=$!; ./uqa 2000 & q=$!; sleep 0.2
bb pkill -9 -o -e uqa; wait $p; echo "p=$?"; kill $q; wait $q
EOS
## pkill --help
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb pkill --help; echo "rc=$?"
EOS
## pkill bad option
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb pkill -z x; echo "rc=$?"
EOS
## pkill a trapping process gets the signal
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bash -c 'exec -a uqtrap bash -c "trap \"echo got usr2; exit 3\" USR2; echo ready; while :; do sleep 0.05; done"' > out & p=$!; sleep 0.5
bb pkill -USR2 uqtrap; echo "rc=$?"; wait $p; echo "p=$?"; cat out
EOS
