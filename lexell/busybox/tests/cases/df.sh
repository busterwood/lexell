## df header
bb df nofile 2>&1 | head -1
## df header -h
bb df -h nofile 2>&1 | head -1
## df header -H
bb df -H nofile 2>&1 | head -1
## df header -m
bb df -m nofile 2>&1 | head -1
## df header -k
bb df -k nofile 2>&1 | head -1
## df header -P
bb df -P nofile 2>&1 | head -1
## df header -T
bb df -T nofile 2>&1 | head -1
## df header -i
bb df -i nofile 2>&1 | head -1
## df header -iP
bb df -iP nofile 2>&1 | head -1
## df header -PT
bb df -PT nofile 2>&1 | head -1
## df header -B sizes
for b in 1 512 1000 4096 1k 1K 1KiB 1M 1MB 1MiB 1G 1GB 2G 3k 10M; do bb df -B $b nofile 2>&1 | head -1; done
## df header -B big
bb df -B 1T nofile 2>&1 | head -1
## df header -B bad
bb df -B x nofile; echo "rc=$?"
## df header -B zero
bb df -B 0 nofile; echo "rc=$?"
## df header -B negative
bb df -B -5 nofile; echo "rc=$?"
## df header -B missing
bb df -B; echo "rc=$?"
## df header -B P
bb df -P -B 1M nofile 2>&1 | head -1
## df POSIXLY_CORRECT header
POSIXLY_CORRECT=1 bb df nofile 2>&1 | head -1
## df POSIXLY_CORRECT with -k
POSIXLY_CORRECT=1 bb df -k nofile 2>&1 | head -1
## df POSIXLY_CORRECT with -m
POSIXLY_CORRECT=1 bb df -m nofile 2>&1 | head -1
## df POSIXLY_CORRECT with -P
POSIXLY_CORRECT=1 bb df -P nofile 2>&1 | head -1
## df -k -m last wins
bb df -k -m nofile 2>&1 | head -1; bb df -m -k nofile 2>&1 | head -1
## df -B -m last wins
bb df -B 1M -m nofile 2>&1 | head -1; bb df -m -B 4096 nofile 2>&1 | head -1
## df -h -k
bb df -h -k nofile 2>&1 | head -1; bb df -k -h nofile 2>&1 | head -1
## df -h -i
bb df -h -i nofile 2>&1 | head -1
## df missing file
bb df nofile; echo "rc=$?"
## df missing and a real one
bb df nofile / | sed 's/[0-9][0-9]*/N/g; s/  */ /g'; echo "rc=$?"
## df root shape
bb df / | sed 's/[0-9][0-9]*/N/g' | awk '{print NF}'
## df root names the mount point
bb df / | tail -1 | awk '{print $NF}'
## df dot
bb df . | awk 'NR==2{print NF}'
## df file
echo x > f; bb df f | awk 'NR==2{print NF}'
## df -T root
bb df -T / | awk '{print NF}'
## df -P root shape
bb df -P / | awk '{print NF}' 
## df -P root capacity
bb df -P / | sed -n 2p | awk '{print ($5 ~ /^[0-9]+%$/)}'
## df -h root shape
bb df -h / | sed -n 2p | awk '{print ($2 ~ /^[0-9.]+[KMGTPEZY]?$/), ($3 ~ /^[0-9.]+[KMGTPEZY]?$/), ($4 ~ /^[0-9.]+[KMGTPEZY]?$/)}'
## df -i root
bb df -i / | sed -n 2p | awk '{print NF, ($2 ~ /^[0-9]+$/)}'
## df -i tmpfs
bb df -i /dev/shm | sed -n 2p | sed 's/[0-9][0-9]*/N/g' | awk '{print $1, $2, $3, $4, $NF}'
## df tmpfs fields
bb df /dev/shm | sed -n 2p | awk '{print $1, $NF}'
## df -T tmpfs
bb df -T /dev/shm | sed -n 2p | awk '{print $1, $2, $NF}'
## df -t tmpfs lists only tmpfs
bb df -t tmpfs | awk 'NR>1{print $1}' | sort -u
## df -t tmpfs with -T
bb df -T -t tmpfs | awk 'NR>1{print $2}' | sort -u
## df -t nothing
bb df -t nosuchfs
## df -t with args
bb df -t nosuchfs / | wc -l
## df -t missing arg
bb df -t; echo "rc=$?"
## df all lists pseudo fs
bb df -a | awk 'NR>1{print $NF}' | sort | head -50 | md5sum | awk '{print length($1)}'
## df -a includes proc
bb df -a | grep -c '/proc$'
## df without -a omits proc
bb df | grep -c ' /proc$'
## df -a proc line
bb df -a /proc | sed -n 2p | awk '{print $1, $NF}'
## df -a count same as mtab minus rootfs
bb df -a | tail -n +2 | wc -l | awk '{print ($1 > 3)}'
## df whole table count
bb df | tail -n +2 | wc -l | awk '{print ($1 >= 1)}'
## df -h whole table units
bb df -h | tail -n +2 | awk '{print ($2 ~ /^[0-9.]+[KMGTPEZY]?$/)}' | sort -u
## df whole table column
bb df | tail -n +2 | awk '{print $NF}' | sort | md5sum | awk '{print length($1)}'
## df percent sign
bb df / | sed -n 2p | awk '{print ($5 ~ /%$/)}'
## df -T whole table type column
bb df -T | tail -n +2 | awk '{print $2}' | sort -u | head -3 | wc -l
## df long device name
bb df -a /dev | sed -n 2p | awk '{print $1}'
## df -a /sys/fs/cgroup
bb df -a /sys/fs/cgroup | sed -n 2p | awk '{print $1, NF}'
## df -P long names
bb df -aP / /sys/fs/cgroup | awk '{print NF}'
## df -h -T root widths
bb df -hT / | sed -n 2p | awk '{print NF}'
## df block device argument
bb df /dev/null | sed -n 2p | awk '{print $1, NF}'
## df bad option
bb df -Z; echo "rc=$?"
## df -- file
bb df -- / | wc -l
## df -k root vs -B 1K
test "$(bb df -k / | sed -n 2p)" = "$(bb df -B 1k / | sed -n 2p)" && echo same
## df -m root is -k /1024
bb df -m / | sed -n 2p | awk '{print ($2 > 0)}'
## df directory of a different mount
mkdir d; bb df d | sed -n 2p | awk '{print $NF}' | grep -c '^/'
## df write error
bb df / > /dev/full; echo "rc=$?"
## df two args
bb df / /dev | wc -l
## df same arg twice
bb df / / | wc -l
## df symlink arg
ln -s / l; bb df l | wc -l
## df dangling symlink
ln -s nowhere l; bb df l; echo "rc=$?"
## df empty arg
bb df ''; echo "rc=$?"
