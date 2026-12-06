# partprobe cases. partprobe only asks the kernel to rescan a device's
# partition table with BLKRRPART; there are no block devices a user namespace
# can open, so the cases cover the argument handling and the ioctl error paths
# on regular files, directories and character devices (BLKRRPART needs a block
# device and returns ENOTTY everywhere else).
## partprobe with no arguments does nothing
bb partprobe; echo "rc=$?"
## partprobe on a regular file
: > f
bb partprobe f; echo "rc=$?"
## partprobe on two regular files dies on the first
: > f; : > g
bb partprobe f g; echo "rc=$?"
## partprobe on a missing file
bb partprobe nosuch; echo "rc=$?"
## partprobe on a directory
mkdir d
bb partprobe d; echo "rc=$?"
## partprobe on /dev/null
bb partprobe /dev/null; echo "rc=$?"
## partprobe on a file without read permission
: > f; chmod 000 f
bb partprobe f; echo "rc=$?"
## partprobe with an unknown option
bb partprobe -x f; echo "rc=$?"
## partprobe with an option after the operand
: > f
bb partprobe f -x; echo "rc=$?"
## partprobe --help
bb partprobe --help
