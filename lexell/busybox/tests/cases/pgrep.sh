## pgrep finds processes by name
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqa
./uqa 1000 & p=$!; ./uqa 1000 & q=$!; sleep 0.2
bb pgrep uqa; echo "rc=$?"
kill $p $q; wait
EOS
## pgrep no match returns 1
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb pgrep nosuchprocess; echo "rc=$?"
EOS
## pgrep without a pattern
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb pgrep; echo "rc=$?"
EOS
## pgrep with two patterns
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb pgrep a b; echo "rc=$?"
EOS
## pgrep -l shows names
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqa
./uqa 1000 & p=$!; sleep 0.2
bb pgrep -l uqa; echo "rc=$?"
kill $p; wait
EOS
## pgrep -l without a full command line
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqa
./uqa 1000 & p=$!; sleep 0.2
bb pgrep -l 'uq.'; echo "rc=$?"
kill $p; wait
EOS
## pgrep -a shows the full command line
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqa
./uqa 1000 & p=$!; sleep 0.2
bb pgrep -a uqa; echo "rc=$?"
kill $p; wait
EOS
## pgrep -f matches the command line
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqa
./uqa 1234 & p=$!; sleep 0.2
bb pgrep -f 1234; echo "rc=$?"; bb pgrep 1234; echo "rc=$?"
kill $p; wait
EOS
## pgrep -fl shows the first word only
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqa
./uqa 1234 & p=$!; sleep 0.2
bb pgrep -fl 1234; echo "rc=$?"
kill $p; wait
EOS
## pgrep -fa shows the whole command line
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqa
./uqa 1234 & p=$!; sleep 0.2
bb pgrep -fa 1234; echo "rc=$?"
kill $p; wait
EOS
## pgrep -f with several arguments and a regex across them
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bash -c 'exec -a "uqarg one two three" sleep 1000' & p=$!; sleep 0.2
bb pgrep -fa 'one two'; bb pgrep -f 'uqarg one'; echo "rc=$?"
kill $p; wait
EOS
## pgrep -x requires a full match
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqa
./uqa 1000 & p=$!; sleep 0.2
bb pgrep -x uqa; echo "rc=$?"; bb pgrep -x uq; echo "rc=$?"; bb pgrep -x 'uq.'; echo "rc=$?"; bb pgrep -x 'qa'; echo "rc=$?"
kill $p; wait
EOS
## pgrep -xf matches the whole command line
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqa
./uqa 1000 & p=$!; sleep 0.2
bb pgrep -xf './uqa 1000'; echo "rc=$?"; bb pgrep -xf './uqa'; echo "rc=$?"; bb pgrep -xf '.*1000'; echo "rc=$?"
kill $p; wait
EOS
## pgrep -o shows the oldest
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqa
./uqa 1000 & p=$!; ./uqa 1000 & q=$!; ./uqa 1000 & r=$!; sleep 0.2
bb pgrep -o uqa; echo "rc=$?"
kill $p $q $r; wait
EOS
## pgrep -n shows the newest
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqa
./uqa 1000 & p=$!; ./uqa 1000 & q=$!; ./uqa 1000 & r=$!; sleep 0.2
bb pgrep -n uqa; echo "rc=$?"; bb pgrep -nl uqa; bb pgrep -na uqa
kill $p $q $r; wait
EOS
## pgrep -n and -o together
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqa
./uqa 1000 & p=$!; ./uqa 1000 & q=$!; sleep 0.2
bb pgrep -on uqa; echo "rc=$?"
kill $p $q; wait
EOS
## pgrep -v inverts the match
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqa
./uqa 1000 & p=$!; sleep 0.2
bb pgrep -v uqa; echo "rc=$?"; bb pgrep -vl uqa
kill $p; wait
EOS
## pgrep -v matching everything
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb pgrep -v .; echo "rc=$?"
EOS
## pgrep lists everything for a match-all pattern
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqa
./uqa 1000 & p=$!; sleep 0.2
bb pgrep -l .; echo "rc=$?"
kill $p; wait
EOS
## pgrep -u root
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqa
./uqa 1000 & p=$!; sleep 0.2
bb pgrep -u root uqa; echo "rc=$?"; bb pgrep -u 0 uqa; bb pgrep -u 1 uqa; echo "rc=$?"
kill $p; wait
EOS
## pgrep -u without a pattern
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqa
./uqa 1000 & p=$!; sleep 0.2
bb pgrep -u root; echo "rc=$?"
kill $p; wait
EOS
## pgrep -U root
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqa
./uqa 1000 & p=$!; sleep 0.2
bb pgrep -U root uqa; echo "rc=$?"; bb pgrep -U 0; bb pgrep -U 5 uqa; echo "rc=$?"
kill $p; wait
EOS
## pgrep -u unknown user
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb pgrep -u nosuchuserxyz; echo "rc=$?"
EOS
## pgrep -U unknown user
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb pgrep -U nosuchuserxyz x; echo "rc=$?"
EOS
## pgrep -u with a name and number mix
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb pgrep -u 0 bash; echo "rc=$?"; bb pgrep -u 12abc bash; echo "rc=$?"
EOS
## pgrep -s selects a session
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqa
setsid ./uqa 1000 & p=$!; ./uqa 1000 & q=$!; sleep 0.2
bb pgrep -s $p; echo "rc=$?"; bb pgrep -s $p uqa; bb pgrep -s 0 uqa; echo "rc=$?"
kill $p $q; wait
EOS
## pgrep -s 0 is the current session
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
sleep 1000 & p=$!; setsid sleep 1000 & q=$!; sleep 0.2
bb pgrep -s 0; echo "rc=$?"
kill $p $q; wait
EOS
## pgrep -P selects children
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqa
./uqa 1000 & p=$!; sleep 0.2
bb pgrep -P $$; echo "rc=$?"; bb pgrep -P $$ uqa; bb pgrep -P $p; echo "rc=$?"
kill $p; wait
EOS
## pgrep -P 0
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb pgrep -P 0; echo "rc=$?"
EOS
## pgrep -P bad number
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb pgrep -P abc x; echo "rc=$?"; bb pgrep -P -1 x; echo "rc=$?"
EOS
## pgrep -s bad number
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb pgrep -s abc x; echo "rc=$?"
EOS
## pgrep -P with -v
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqa
./uqa 1000 & p=$!; sleep 0.2
bb pgrep -v -P $$ ; echo "rc=$?"; bb pgrep -vP $$ uqa; echo "rc=$?"
kill $p; wait
EOS
## pgrep combined filters
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqa
./uqa 1000 & p=$!; sleep 0.2
bb pgrep -u root -P $$ -s 0 uqa; echo "rc=$?"
kill $p; wait
EOS
## pgrep a kernel-thread-like process without a command line (zombie)
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
sh -c 'sleep 0 & exec sleep 5' & p=$!; sleep 0.5
bb pgrep -l -P $p; echo "rc=$?"; bb pgrep -a -P $p
kill $p; wait
EOS
## pgrep matches comm when argv0 differs
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bash -c 'exec -a uqargv0 sleep 1000' & p=$!; sleep 0.2
bb pgrep uqargv0; bb pgrep -l '^sleep$'; bb pgrep -l uqargv0; bb pgrep -f -l '^sleep$'
kill $p; wait
EOS
## pgrep prints argv0 of a matched process even when comm matched
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bash -c 'exec -a uqargv0 sleep 1000' & p=$!; sleep 0.2
bb pgrep -l sleep
kill $p; wait
EOS
## pgrep regular expression alternatives
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqa; ln -s "$(command -v sleep)" uqb
./uqa 1000 & p=$!; ./uqb 1000 & q=$!; sleep 0.2
bb pgrep -l 'uqa|uqb'; bb pgrep -l '^uq[ab]$'; bb pgrep -l 'UQA'; echo "rc=$?"
kill $p $q; wait
EOS
## pgrep bad regex
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb pgrep '('; echo "rc=$?"
EOS
## pgrep bad regex with -f
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb pgrep -f 'a\{'; echo "rc=$?"
EOS
## pgrep empty pattern matches everything
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb pgrep ''; echo "rc=$?"
EOS
## pgrep never reports itself
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb pgrep pgrep; echo "rc=$?"; bb pgrep -f pgrep; echo "rc=$?"
EOS
## pgrep -e is accepted
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqa
./uqa 1000 & p=$!; sleep 0.2
bb pgrep -e uqa; echo "rc=$?"
kill $p; wait
EOS
## pgrep -o -l
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqa
./uqa 1000 & p=$!; ./uqa 2000 & q=$!; sleep 0.2
bb pgrep -ol uqa; bb pgrep -ofa uqa
kill $p $q; wait
EOS
## pgrep -lx
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqa
./uqa 1000 & p=$!; sleep 0.2
bb pgrep -lx uqa; bb pgrep -ax uqa
kill $p; wait
EOS
## pgrep with a control character in the command line
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bash -c 'exec -a "$(printf "uqctl\001x")" sleep 1000' & p=$!; sleep 0.2
bb pgrep -fa uqctl | od -c | head -3
kill $p; wait
EOS
## pgrep -f an empty-argument command line
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bash -c 'exec -a uqempty sleep 1000' & p=$!; sleep 0.2
bb pgrep -fl uqempty; bb pgrep -fa uqempty
kill $p; wait
EOS
## pgrep bad option
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb pgrep -z x; echo "rc=$?"
EOS
## pgrep --help
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb pgrep --help; echo "rc=$?"
EOS
## pgrep -- stops options
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqa
./uqa 1000 & p=$!; sleep 0.2
bb pgrep -- uqa; echo "rc=$?"
kill $p; wait
EOS
## pgrep a long command line
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqa
./uqa 1000 $(seq 1 400 | tr '\n' ' ') & p=$!; sleep 0.2
bb pgrep -fa uqa | wc -c; bb pgrep -fl uqa | wc -c; bb pgrep -f ' 399 ' ; echo "rc=$?"
kill $p; wait
EOS
## pgrep a process whose name has 15 characters or more
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqabcdefghijklmnopq
./uqabcdefghijklmnopq 1000 & p=$!; sleep 0.2
bb pgrep -l uqabcdefghijklm; bb pgrep -lx uqabcdefghijklmnopq; bb pgrep -lx uqabcdefghijklm
kill $p; wait
EOS
