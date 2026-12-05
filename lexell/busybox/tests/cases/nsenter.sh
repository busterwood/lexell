## nsenter no target
bb nsenter -p echo; echo "rc=$?"
## nsenter bad option
bb nsenter -z; echo "rc=$?"
## nsenter --help
bb nsenter --help; echo "rc=$?"
## nsenter own user namespace
bb nsenter -t $$ -U echo x; echo "rc=$?"
## nsenter missing target process
bb nsenter -t 99999999 -m echo x; echo "rc=$?"
## nsenter namespace file missing
bb nsenter -m/nonexistent echo x; echo "rc=$?"
## nsenter ns file attached
bb nsenter --mount=/proc/self/ns/mnt echo x; echo "rc=$?"
## nsenter target pid own namespaces
bb nsenter -t $$ -m -u -i -n -p echo x; echo "rc=$?"
## nsenter in a user namespace [root]
sleep 1 & p=$!; bb nsenter -t $p -m -u -i -n echo entered; echo "rc=$?"; wait
## nsenter root and wd
sleep 1 & p=$!; bb nsenter -t $p -r -w pwd; echo "rc=$?"; wait
## nsenter root without target
bb nsenter -r echo; echo "rc=$?"
## nsenter wd with path
mkdir d; bb nsenter -w$PWD/d pwd | sed "s|$PWD|CASE|"
## nsenter wd long with path
mkdir d; bb nsenter --wd=$PWD/d pwd | sed "s|$PWD|CASE|"
## nsenter wd missing path
bb nsenter -w/nonexistent pwd; echo "rc=$?"
## nsenter setuid setgid [root]
bb nsenter -S 0 -G 0 id -u; echo "rc=$?"
## nsenter setuid big
bb nsenter -S 0 -G 0 id -u; echo "rc=$?"
## nsenter preserve credentials
bb nsenter --preserve-credentials -t $$ -U echo x; echo "rc=$?"
## nsenter no-fork
bb nsenter -F -t $$ -p echo x; echo "rc=$?"
## nsenter program not found
bb nsenter -S 0 /nonexistent/prog; echo "rc=$?"
## nsenter options after program
bb nsenter -w$PWD echo -m -u
## nsenter bad target
bb nsenter -t x echo; echo "rc=$?"
## nsenter with unshare namespace of a child [root]
bb unshare -m -r sh -c 'bb() { :; }; echo ok'
## nsenter -p forks and dies of the signal that killed its child [root]
unshare -pf sleep 5 & u=$!; sleep 0.3; t=$(pgrep -P $u)
bb nsenter -t $t -p sh -c 'exit 5'; echo "rc=$?"
{ bb nsenter -t $t -p sh -c 'kill -TERM $$'; } 2>/dev/null; echo "rc=$?"
{ bb nsenter -t $t -p sh -c 'kill -USR1 $$'; } 2>/dev/null; echo "rc=$?"
bb nsenter -F -t $t -p sh -c 'exit 6'; echo "rc=$?"
kill $u; wait
