## mountpoint root
bb mountpoint /; echo "rc=$?"
## mountpoint /proc
bb mountpoint /proc; echo "rc=$?"
## mountpoint plain dir
mkdir d; bb mountpoint d; echo "rc=$?"
## mountpoint -q mounted
bb mountpoint -q /; echo "rc=$?"
## mountpoint -q not mounted
mkdir d; bb mountpoint -q d; echo "rc=$?"
## mountpoint -d root
bb mountpoint -d / | grep -cE '^[0-9]+:[0-9]+$'
## mountpoint -d same as ref device numbers
mkdir d; bb mountpoint -d d; echo "rc=$?"
## mountpoint -n root
bb mountpoint -n / | sed 's|^[^ ]* |DEV |'; echo "rc=$?"
## mountpoint -n plain dir
mkdir d; bb mountpoint -n d | sed 's|^[^ ]* |DEV |'; echo "rc=$?"
## mountpoint -dn
bb mountpoint -dn / | sed 's|^[^ ]* |DEV |' | tail -1
## mountpoint on a file
touch f; bb mountpoint f; echo "rc=$?"
## mountpoint on a file -q
touch f; bb mountpoint -q f; echo "rc=$?"
## mountpoint missing
bb mountpoint /nonexistent; echo "rc=$?"
## mountpoint symlink to dir is not followed
mkdir d; ln -s d l; bb mountpoint l; echo "rc=$?"
## mountpoint -x block device
bb mountpoint -x /dev/null; echo "rc=$?"
## mountpoint -x on a file
touch f; bb mountpoint -x f; echo "rc=$?"
## mountpoint -x missing
bb mountpoint -x /nonexistent; echo "rc=$?"
## mountpoint -x -q
bb mountpoint -xq /dev/null; echo "rc=$?"
## mountpoint -x symlink followed
ln -s /dev/null l; bb mountpoint -x l; echo "rc=$?"
## mountpoint no arguments
bb mountpoint; echo "rc=$?"
## mountpoint two arguments
bb mountpoint / /proc; echo "rc=$?"
## mountpoint bad option
bb mountpoint -z /; echo "rc=$?"
## mountpoint dotdot path
mkdir d; bb mountpoint d/..; echo "rc=$?"
## mountpoint trailing slash
bb mountpoint /proc/; echo "rc=$?"
