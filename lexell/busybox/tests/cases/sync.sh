## sync no arguments
bb sync; echo "rc=$?"
## sync a file
echo x > f; bb sync f; echo "rc=$?"
## sync -d
echo x > f; bb sync -d f; echo "rc=$?"
## sync -f
echo x > f; bb sync -f f; echo "rc=$?"
## sync -d -f conflict (last wins)
echo x > f; bb sync -d -f f; echo "rc=$?"; bb sync -f -d f; echo "rc=$?"
## sync -df
echo x > f; bb sync -df f; echo "rc=$?"
## sync missing file
bb sync nofile; echo "rc=$?"
## sync missing and present
echo x > f; bb sync nofile f nofile2; echo "rc=$?"
## sync directory
mkdir d; bb sync d; echo "rc=$?"; bb sync -d d; echo "rc=$?"; bb sync -f d; echo "rc=$?"
## sync several files
echo x > f; echo y > g; bb sync f g; echo "rc=$?"
## sync option only
bb sync -d; echo "rc=$?"
## sync -f only
bb sync -f; echo "rc=$?"
## sync bad option
bb sync -Z; echo "rc=$?"
## sync -- name
echo x > ./-d; bb sync -- -d; echo "rc=$?"
## sync a device
bb sync /dev/null; echo "rc=$?"
## sync a fifo
mkfifo p; bb sync p; echo "rc=$?"
## sync unreadable file [root]
echo x > f; chmod 000 f; bb sync f; echo "rc=$?"
## sync unreadable file
echo x > f; chmod 000 f; bb sync f; echo "rc=$?"; chmod 600 f
## sync a proc file
bb sync /proc/version; echo "rc=$?"
## sync -d a proc file
bb sync -d /proc/version; echo "rc=$?"
## sync empty name
bb sync ''; echo "rc=$?"
## sync long name
bb sync "$(printf 'a%.0s' $(seq 1 300))"; echo "rc=$?"
## sync symlink
echo x > f; ln -s f l; bb sync l; echo "rc=$?"
## sync dangling symlink
ln -s nowhere l; bb sync l; echo "rc=$?"
