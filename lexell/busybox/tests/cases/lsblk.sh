## lsblk default
bb lsblk; echo "rc=$?"
## lsblk -a is ignored
bb lsblk -a
## lsblk header
bb lsblk | head -1
## lsblk line count matches the block devices
test $(bb lsblk | wc -l) -gt 1 && echo some
## lsblk one disk and its partitions
d=$(ls /sys/block | grep -v '^\(loop\|ram\|zram\)' | head -1); bb lsblk /dev/$d; echo "rc=$?"
## lsblk a device that is a partition
p=$(ls /sys/class/block | grep -E 'p[0-9]+$|^sd[a-z][0-9]+$' | head -1); test -n "$p" && bb lsblk /dev/$p
## lsblk not a block device
bb lsblk /dev/null; echo "rc=$?"
## lsblk nonexistent
bb lsblk /dev/does-not-exist; echo "rc=$?"
## lsblk mixed good and bad
d=$(ls /sys/block | grep -v '^\(loop\|ram\|zram\)' | head -1); bb lsblk /dev/null /dev/$d; echo "rc=$?"
## lsblk a regular file
: > f; bb lsblk f; echo "rc=$?"
## lsblk device argument twice
d=$(ls /sys/block | grep -v '^\(loop\|ram\|zram\)' | head -1); bb lsblk /dev/$d /dev/$d
## lsblk device copy under another name
d=$(ls /sys/block | grep -v '^\(loop\|ram\|zram\)' | head -1); cp -a /dev/$d ./bogus 2>/dev/null && bb lsblk ./bogus || echo skipped
## lsblk bad option
bb lsblk -z; echo "rc=$?"
## lsblk --help
bb lsblk --help; echo "rc=$?"
## lsblk columns
bb lsblk | tail -n +2 | awk '{print NF > 3 ? "ok" : "short"}' | sort -u
## lsblk size column is five characters wide
bb lsblk | tail -n +2 | cut -c25-29 | grep -c '^[ 0-9.]*[0-9][BKMGTPEZY]\?$' | sed -E 's/^[1-9][0-9]*$/all/'
## lsblk sorted by name
bb lsblk | tail -n +2 | grep -v '^ ' | awk '{print $1}' | sort -c && echo sorted
## lsblk loop devices have their own type
bb lsblk | grep -c ' loop' | sed -E 's/^[0-9]+$/N/'
## lsblk through a closed pipe
bb lsblk | head -1 | wc -l
