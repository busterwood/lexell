## fsync no arguments
bb fsync; echo "rc=$?"
## fsync a file
echo x > f; bb fsync f; echo "rc=$?"
## fsync -d
echo x > f; bb fsync -d f; echo "rc=$?"
## fsync several
echo x > f; echo y > g; bb fsync f g; echo "rc=$?"
## fsync missing file
bb fsync nofile; echo "rc=$?"
## fsync missing and present
echo x > f; bb fsync nofile f nofile2; echo "rc=$?"
## fsync directory
mkdir d; bb fsync d; echo "rc=$?"; bb fsync -d d; echo "rc=$?"
## fsync -f is not an option
echo x > f; bb fsync -f f; echo "rc=$?"
## fsync bad option
bb fsync -Z f; echo "rc=$?"
## fsync -d only
bb fsync -d; echo "rc=$?"
## fsync -- name
echo x > ./-d; bb fsync -- -d; echo "rc=$?"
## fsync /dev/null
bb fsync /dev/null; echo "rc=$?"
## fsync fifo
mkfifo p; bb fsync p; echo "rc=$?"
## fsync a proc file
bb fsync /proc/version; echo "rc=$?"
## fsync -d proc file
bb fsync -d /proc/version; echo "rc=$?"
## fsync unreadable file
echo x > f; chmod 000 f; bb fsync f; echo "rc=$?"; chmod 600 f
## fsync empty name
bb fsync ''; echo "rc=$?"
## fsync read-only file
echo x > f; chmod 444 f; bb fsync f; echo "rc=$?"
## fsync symlink
echo x > f; ln -s f l; bb fsync l; echo "rc=$?"
## fsync dangling symlink
ln -s nowhere l; bb fsync l; echo "rc=$?"
## fsync does not change the file
echo hello > f; bb fsync f; cat f
