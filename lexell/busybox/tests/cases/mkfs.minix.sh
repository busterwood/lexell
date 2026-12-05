## mkfs.minix 1M image
truncate -s 1M img
bb mkfs.minix img; echo "rc=$?"; md5sum < img
## mkfs.minix the testsuite image
dd if=/dev/zero of=img bs=1k count=1024 2>/dev/null
bb mkfs.minix img; md5sum < img
## mkfs.minix header bytes
truncate -s 1M img
bb mkfs.minix img >/dev/null; od -An -tx1 -j1024 -N24 img; od -An -tx1 -j10240 -N40 img
## mkfs.minix -v version 2
truncate -s 2M img
bb mkfs.minix -v img; echo "rc=$?"; md5sum < img
## mkfs.minix -n 14
truncate -s 1M img
bb mkfs.minix -n 14 img; md5sum < img
## mkfs.minix -n 30
truncate -s 1M img
bb mkfs.minix -n 30 img; md5sum < img
## mkfs.minix -v -n 14
truncate -s 1M img
bb mkfs.minix -v -n 14 img; md5sum < img
## mkfs.minix -n bad value
truncate -s 1M img
bb mkfs.minix -n 20 img; echo "rc=$?"
## mkfs.minix -n not a number
truncate -s 1M img
bb mkfs.minix -n abc img; echo "rc=$?"
## mkfs.minix -i inodes
truncate -s 1M img
bb mkfs.minix -i 100 img; echo "rc=$?"; md5sum < img
## mkfs.minix -i rounds to a full block
truncate -s 1M img
bb mkfs.minix -i 33 img; bb mkfs.minix -v -i 17 img
## mkfs.minix -i huge is clamped
truncate -s 4M img
bb mkfs.minix -i 99999999 img; echo "rc=$?"
## mkfs.minix -i not a number
truncate -s 1M img
bb mkfs.minix -i x img; echo "rc=$?"
## mkfs.minix -i with too many inodes for a small fs
truncate -s 16k img
bb mkfs.minix -i 200 img; echo "rc=$?"
## mkfs.minix size operand extends a file
: > img
bb mkfs.minix img 512; echo "rc=$?"; stat -c %s img; md5sum < img
## mkfs.minix size operand smaller than file
truncate -s 2M img
bb mkfs.minix img 300; echo "rc=$?"; stat -c %s img
## mkfs.minix size operand too small
: > img
bb mkfs.minix img 8; echo "rc=$?"
## mkfs.minix size operand 16 is the minimum
: > img
bb mkfs.minix img 16; echo "rc=$?"; stat -c %s img
## mkfs.minix size operand bad
: > img
bb mkfs.minix img abc; echo "rc=$?"
## mkfs.minix v1 limited to 65535 blocks
truncate -s 80M img
bb mkfs.minix img; echo "rc=$?"; md5sum < img
## mkfs.minix v2 with 80M
truncate -s 80M img
bb mkfs.minix -v img; echo "rc=$?"; md5sum < img
## mkfs.minix tiny file
truncate -s 8k img
bb mkfs.minix img; echo "rc=$?"
## mkfs.minix empty file
: > img
bb mkfs.minix img; echo "rc=$?"
## mkfs.minix missing file
bb mkfs.minix nofile; echo "rc=$?"
## mkfs.minix no arguments
bb mkfs.minix; echo "rc=$?"
## mkfs.minix bad option
bb mkfs.minix -x img; echo "rc=$?"
## mkfs.minix --help
bb mkfs.minix --help 2>&1 | head -3
## mkfs.minix directory
mkdir d; bb mkfs.minix d; echo "rc=$?"
## mkfs.minix read only
truncate -s 1M img; chmod 444 img
bb mkfs.minix img; echo "rc=$?"
## mkfs.minix -c checks for bad blocks
truncate -s 256k img
bb mkfs.minix -c img; echo "rc=$?"; md5sum < img
## mkfs.minix -c with v2
truncate -s 256k img
bb mkfs.minix -v -c img; echo "rc=$?"; md5sum < img
## mkfs.minix -l bad blocks list
truncate -s 1M img; printf '20\n21\n300\n' > bad
bb mkfs.minix -l bad img; echo "rc=$?"; md5sum < img
## mkfs.minix -l bad blocks list without final newline
truncate -s 1M img; printf '20\n21\n300' > bad
bb mkfs.minix -l bad img; echo "rc=$?"; md5sum < img
## mkfs.minix -l many bad blocks use indirect blocks
truncate -s 1M img; seq 20 40 > bad
bb mkfs.minix -l bad img; echo "rc=$?"; md5sum < img
## mkfs.minix -l very many bad blocks use double indirect blocks
truncate -s 1M img; seq 20 700 > bad
bb mkfs.minix -l bad img; echo "rc=$?"; md5sum < img
## mkfs.minix -v -l bad blocks
truncate -s 1M img; seq 50 70 > bad
bb mkfs.minix -v -l bad img; echo "rc=$?"; md5sum < img
## mkfs.minix -v -l
truncate -s 2M img; seq 50 400 > bad
bb mkfs.minix -v -l bad img; echo "rc=$?"; md5sum < img
## mkfs.minix -l too many bad blocks
truncate -s 1M img; seq 20 900 > bad
bb mkfs.minix -l bad img; echo "rc=$?"
## mkfs.minix -l missing list
truncate -s 1M img
bb mkfs.minix -l nolist img; echo "rc=$?"
## mkfs.minix -v -l bad blocks below the first data zone (the reference segfaults on it) [skip]
truncate -s 1M img; seq 20 22 > bad
bb mkfs.minix -v -l bad img; echo "rc=$?"
## mkfs.minix -n 14 -l bad blocks
truncate -s 1M img; printf '20\n' > bad
bb mkfs.minix -n 14 -l bad img; echo "rc=$?"; md5sum < img
## mkfs.minix on a nonzero image overwrites the headers
dd if=/dev/zero bs=1k count=300 2>/dev/null | tr '\0' 'x' > img
bb mkfs.minix img >/dev/null; od -An -c -N16 img; od -An -tx1 -j1024 -N24 img
## mkfs.minix write failure is reported
truncate -s 1M img
(ulimit -f 1; trap '' XFSZ; bb mkfs.minix img; echo "rc=$?")
## mkfs.minix write failure at the superblock
truncate -s 1M img; printf '30\n' > bad
(ulimit -f 1; trap '' XFSZ; bb mkfs.minix -c img; echo "rc=$?")
## mkfs.minix extra operands after size are ignored
: > img
bb mkfs.minix img 64 extra; echo "rc=$?"; stat -c %s img
## mkfs.minix /dev/null
bb mkfs.minix /dev/null; echo "rc=$?"
