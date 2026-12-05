## mknod fifo
bb mknod p p; ls -l p | cut -c1-10
## mknod fifo with mode
bb mknod -m 600 p p; ls -l p | cut -c1-10
## mknod fifo with extra operand
bb mknod p p 1 2; echo "rc=$?"
## mknod char device needs numbers
bb mknod c c; echo "rc=$?"; bb mknod c c 1; echo "rc=$?"
## mknod bad type
bb mknod x z; echo "rc=$?"; bb mknod x ""; echo "rc=$?"
## mknod no operands
bb mknod; echo "rc=$?"; bb mknod n; echo "rc=$?"
## mknod too many operands
bb mknod c c 1 2 3; echo "rc=$?"
## mknod bad major
bb mknod c c abc 2; echo "rc=$?"; bb mknod c c 1 -2; echo "rc=$?"; bb mknod c c 99999 1; echo "rc=$?"; bb mknod c c 1 9999999; echo "rc=$?"
## mknod existing
touch f; bb mknod f p; echo "rc=$?"
## mknod invalid mode
bb mknod -m 99 p p; echo "rc=$?"
## mknod char device as root [root]
bb mknod null c 1 3; echo "rc=$?"; ls -l null | cut -c1-1
## mknod block device as root [root]
bb mknod b b 7 0; echo "rc=$?"; ls -l b | cut -c1-1
## mknod u is a char device as root [root]
bb mknod u u 1 5; echo "rc=$?"; ls -l u | cut -c1-1
## mknod -m with device and exact mode [root]
bb mknod -m 640 d c 1 7; echo "rc=$?"; ls -l d | cut -c1-10
## mknod bad option
bb mknod -x p p; echo "rc=$?"
## mknod missing directory
bb mknod nodir/p p; echo "rc=$?"
## mknod fifo with umask and -m
umask 077; bb mknod -m 666 p p; ls -l p | cut -c1-10
## mknod device numbers with hex
bb mknod c c 0x1 0x3; echo "rc=$?"
