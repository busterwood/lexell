## top -bn1 shows the process list
export -f bb
unshare -rpfm --mount-proc bash <<'EOS'
fakeproc() {
printf 'cpu  100 5 50 1000 20 3 4 0 0 0\ncpu0 100 5 50 1000 20 3 4 0 0 0\nintr 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '   8       0 sda 12345 6789 1234567 8901 2345 6789 123456 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
mount --bind ds0 /proc/diskstats
}
fakeproc2() {
printf 'cpu  150 5 80 1100 25 3 6 0 0 0\ncpu0 150 5 80 1100 25 3 6 0 0 0\nintr 1\n' > st0
printf '5001.25 4001.00\n' > up0
printf '   8       0 sda 12445 6789 1235567 8901 2445 6789 123956 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
}
fakemp() {
printf 'cpu  300 10 150 3000 60 9 12 0 5 0\ncpu0 100 5 50 1000 20 3 4 0 2 0\ncpu1 200 5 100 2000 40 6 8 0 3 0\nintr 5000 1 2 3\nctxt 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        100        200   IO-APIC   1-edge      i8042\nNMI:          3          4   Non-maskable interrupts\n LOC:       1000       2000   Local timer interrupts\n' > intr0
mount --bind intr0 /proc/interrupts
printf '                    CPU0       CPU1\n          HI:          1          2\n       TIMER:        100        200\n      NET_RX:         10         20\n       SCHED:       5000       6000\n' > soft0
mount --bind soft0 /proc/softirqs
}
fakemp2() {
printf 'cpu  400 10 250 3200 70 12 18 0 5 0\ncpu0 150 5 90 1100 25 4 6 0 2 0\ncpu1 250 5 160 2100 45 8 12 0 3 0\nintr 5600 1 2 3\n' > st0
printf '5001.25 4001.00\n' > up0
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        150        260   IO-APIC   1-edge      i8042\nNMI:          5          6   Non-maskable interrupts\n LOC:       1500       2600   Local timer interrupts\n' > intr0
printf '                    CPU0       CPU1\n          HI:          2          3\n       TIMER:        150        260\n      NET_RX:         15         25\n       SCHED:       5300       6400\n' > soft0
}
fakemp3() {
printf 'cpu  500 10 300 3300 80 15 20 0 5 0\ncpu0 200 5 120 1150 30 5 7 0 2 0\ncpu1 300 5 180 2150 50 10 13 0 3 0\nintr 6000 1 2 3\n' > st0
printf '5002.25 4002.00\n' > up0
}
fakevm() {
printf 'cpu  100 10 50 1000 20 3 4 5 6 7\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 5000 1 2 3\nctxt 123456\nbtime 1\nprocesses 99\nprocs_running 3\nprocs_blocked 2\n' > st0
mount --bind st0 /proc/stat
printf 'nr_free_pages 1\npswpin 10\npswpout 20\npgpgin 3000\npgpgout 4000\npgfault 1\n' > vm0
mount --bind vm0 /proc/vmstat
printf 'MemTotal:       16000000 kB\nMemFree:         8000000 kB\nBuffers:           50000 kB\nCached:          3000000 kB\nSwapCached:            0 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nSReclaimable:     200000 kB\n' > mi0
mount --bind mi0 /proc/meminfo
}
fakevm2() {
printf 'cpu  200 20 100 1100 50 6 8 5 10 8\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 9000 1 2 3\nctxt 223456\nprocs_running 1\nprocs_blocked 0\n' > st0
printf 'nr_free_pages 1\npswpin 100\npswpout 220\npgpgin 93000\npgpgout 4400000\n' > vm0
printf 'MemTotal:       16000000 kB\nMemFree:         7000000 kB\nBuffers:           60000 kB\nCached:          3100000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1400000 kB\nSReclaimable:     300000 kB\n' > mi0
}
nmroot() {
mkdir -p fp/net fp/sys/fs
printf 'Linux version 6.1.0 (x@y) #1 SMP\n' > fp/version
printf 'cpu  1000 100 500 8000 200 50 25 0 0 0\ncpu0 1000 100 500 8000 200 50 25 0 0 0\nintr 123456 10 20 30\nctxt 987654\nbtime 1\nprocesses 4321\nprocs_running 1\n' > fp/stat
printf '0.10 0.20 0.30 2/345 6789\n' > fp/loadavg
printf 'Inter-|   Receive                                                |  Transmit\n face |bytes    packets errs drop fifo frame compressed multicast|bytes    packets errs drop fifo colls carrier compressed\n    lo: 1000000      100    0    0    0     0          0         0  1000000      100    0    0    0     0       0          0\n  eth0: 5000000    5000    0    0    0     0          0         0  2000000     2000    0    0    0     0       0          0\n' > fp/net/dev
printf 'MemTotal:       16000000 kB\nMemFree:         4000000 kB\nBuffers:          500000 kB\nCached:          2000000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nDirty:              1234 kB\nWriteback:            56 kB\nSlab:             300000 kB\n' > fp/meminfo
printf '   8       0 sda 100 0 2000 0 50 0 800 0 0 0 0\n   8       1 sda1 10 0 200 0 5 0 80 0 0 0 0\n   8       2 sda2 10 0 200 0 5 0 80 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n' > fp/diskstats
printf '3000\t0\t9000000\n' > fp/sys/fs/file-nr
}
# feedfifo FILE PREFIX N: FILE (in fp) becomes a FIFO that hands out PREFIX1.. PREFIXN, one per open
feedfifo() {
rm -f "fp/$1"
mkfifo "fp/$1"
( for i in $(seq 1 $3); do cat "$2$i" > "fp/$1"; sleep 0.05; done; sleep 30 ) &
}
# fakepid PID PPID COMM STATE UTIME STIME RSS CPU ARGS...: fp/PID with stat, cmdline, smaps
fakepid() {
d=fp/$1; mkdir -p $d
printf '%s (%s) %s %s 1 1 0 -1 0 0 0 0 0 %s %s 0 0 20 0 1 0 100 1000000 %s 0 0 0 0 0 0 0 0 0 0 0 0 0 17 %s 0 0 0 0 0\n' "$1" "$3" "$4" "$2" "$5" "$6" "$7" "$8" > $d/stat
shift 8
if [ $# -gt 0 ]; then printf '%s\0' "$@" > $d/cmdline; else : > $d/cmdline; fi
}
# toproot: fp with /proc/stat (1 cpu + 2 cpus), meminfo, loadavg and a few processes
toproot() {
mkdir -p fp
printf 'cpu  1000 100 500 8000 200 50 25 0 0 0\ncpu0 600 60 300 4000 100 30 15 0 0 0\ncpu1 400 40 200 4000 100 20 10 0 0 0\nintr 1\n' > fp/stat
printf 'MemTotal:       16000000 kB\nMemFree:         4000000 kB\nMemShared:          1000 kB\nShmem:              2000 kB\nBuffers:          500000 kB\nCached:          2000000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nDirty:              1234 kB\nWriteback:            56 kB\nAnonPages:       3000000 kB\nMapped:           400000 kB\nSlab:             300000 kB\n' > fp/meminfo
printf '0.10 0.20 0.30 2/345 6789\n' > fp/loadavg
fakepid 1 0 init S 10 5 4000 0 /sbin/init splash
fakepid 20 1 bash S 100 50 30000 1 -bash
fakepid 300 20 sleeper R 5000 1000 123456 0 /usr/bin/sleeper 100 --flag
fakepid 4000 20 kthreadd S 0 0 0 0
fakepid 55555 300 worker D 20 20 9999999 0 /opt/app/worker one two
}
toproot
mount --bind fp /proc
timeout 20 bb top -bn1 -d 0.1 > o.top; sed -E 's/ +/ /g' o.top
EOS
## top -bn1 header lines
export -f bb
unshare -rpfm --mount-proc bash <<'EOS'
fakeproc() {
printf 'cpu  100 5 50 1000 20 3 4 0 0 0\ncpu0 100 5 50 1000 20 3 4 0 0 0\nintr 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '   8       0 sda 12345 6789 1234567 8901 2345 6789 123456 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
mount --bind ds0 /proc/diskstats
}
fakeproc2() {
printf 'cpu  150 5 80 1100 25 3 6 0 0 0\ncpu0 150 5 80 1100 25 3 6 0 0 0\nintr 1\n' > st0
printf '5001.25 4001.00\n' > up0
printf '   8       0 sda 12445 6789 1235567 8901 2445 6789 123956 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
}
fakemp() {
printf 'cpu  300 10 150 3000 60 9 12 0 5 0\ncpu0 100 5 50 1000 20 3 4 0 2 0\ncpu1 200 5 100 2000 40 6 8 0 3 0\nintr 5000 1 2 3\nctxt 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        100        200   IO-APIC   1-edge      i8042\nNMI:          3          4   Non-maskable interrupts\n LOC:       1000       2000   Local timer interrupts\n' > intr0
mount --bind intr0 /proc/interrupts
printf '                    CPU0       CPU1\n          HI:          1          2\n       TIMER:        100        200\n      NET_RX:         10         20\n       SCHED:       5000       6000\n' > soft0
mount --bind soft0 /proc/softirqs
}
fakemp2() {
printf 'cpu  400 10 250 3200 70 12 18 0 5 0\ncpu0 150 5 90 1100 25 4 6 0 2 0\ncpu1 250 5 160 2100 45 8 12 0 3 0\nintr 5600 1 2 3\n' > st0
printf '5001.25 4001.00\n' > up0
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        150        260   IO-APIC   1-edge      i8042\nNMI:          5          6   Non-maskable interrupts\n LOC:       1500       2600   Local timer interrupts\n' > intr0
printf '                    CPU0       CPU1\n          HI:          2          3\n       TIMER:        150        260\n      NET_RX:         15         25\n       SCHED:       5300       6400\n' > soft0
}
fakemp3() {
printf 'cpu  500 10 300 3300 80 15 20 0 5 0\ncpu0 200 5 120 1150 30 5 7 0 2 0\ncpu1 300 5 180 2150 50 10 13 0 3 0\nintr 6000 1 2 3\n' > st0
printf '5002.25 4002.00\n' > up0
}
fakevm() {
printf 'cpu  100 10 50 1000 20 3 4 5 6 7\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 5000 1 2 3\nctxt 123456\nbtime 1\nprocesses 99\nprocs_running 3\nprocs_blocked 2\n' > st0
mount --bind st0 /proc/stat
printf 'nr_free_pages 1\npswpin 10\npswpout 20\npgpgin 3000\npgpgout 4000\npgfault 1\n' > vm0
mount --bind vm0 /proc/vmstat
printf 'MemTotal:       16000000 kB\nMemFree:         8000000 kB\nBuffers:           50000 kB\nCached:          3000000 kB\nSwapCached:            0 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nSReclaimable:     200000 kB\n' > mi0
mount --bind mi0 /proc/meminfo
}
fakevm2() {
printf 'cpu  200 20 100 1100 50 6 8 5 10 8\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 9000 1 2 3\nctxt 223456\nprocs_running 1\nprocs_blocked 0\n' > st0
printf 'nr_free_pages 1\npswpin 100\npswpout 220\npgpgin 93000\npgpgout 4400000\n' > vm0
printf 'MemTotal:       16000000 kB\nMemFree:         7000000 kB\nBuffers:           60000 kB\nCached:          3100000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1400000 kB\nSReclaimable:     300000 kB\n' > mi0
}
nmroot() {
mkdir -p fp/net fp/sys/fs
printf 'Linux version 6.1.0 (x@y) #1 SMP\n' > fp/version
printf 'cpu  1000 100 500 8000 200 50 25 0 0 0\ncpu0 1000 100 500 8000 200 50 25 0 0 0\nintr 123456 10 20 30\nctxt 987654\nbtime 1\nprocesses 4321\nprocs_running 1\n' > fp/stat
printf '0.10 0.20 0.30 2/345 6789\n' > fp/loadavg
printf 'Inter-|   Receive                                                |  Transmit\n face |bytes    packets errs drop fifo frame compressed multicast|bytes    packets errs drop fifo colls carrier compressed\n    lo: 1000000      100    0    0    0     0          0         0  1000000      100    0    0    0     0       0          0\n  eth0: 5000000    5000    0    0    0     0          0         0  2000000     2000    0    0    0     0       0          0\n' > fp/net/dev
printf 'MemTotal:       16000000 kB\nMemFree:         4000000 kB\nBuffers:          500000 kB\nCached:          2000000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nDirty:              1234 kB\nWriteback:            56 kB\nSlab:             300000 kB\n' > fp/meminfo
printf '   8       0 sda 100 0 2000 0 50 0 800 0 0 0 0\n   8       1 sda1 10 0 200 0 5 0 80 0 0 0 0\n   8       2 sda2 10 0 200 0 5 0 80 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n' > fp/diskstats
printf '3000\t0\t9000000\n' > fp/sys/fs/file-nr
}
# feedfifo FILE PREFIX N: FILE (in fp) becomes a FIFO that hands out PREFIX1.. PREFIXN, one per open
feedfifo() {
rm -f "fp/$1"
mkfifo "fp/$1"
( for i in $(seq 1 $3); do cat "$2$i" > "fp/$1"; sleep 0.05; done; sleep 30 ) &
}
# fakepid PID PPID COMM STATE UTIME STIME RSS CPU ARGS...: fp/PID with stat, cmdline, smaps
fakepid() {
d=fp/$1; mkdir -p $d
printf '%s (%s) %s %s 1 1 0 -1 0 0 0 0 0 %s %s 0 0 20 0 1 0 100 1000000 %s 0 0 0 0 0 0 0 0 0 0 0 0 0 17 %s 0 0 0 0 0\n' "$1" "$3" "$4" "$2" "$5" "$6" "$7" "$8" > $d/stat
shift 8
if [ $# -gt 0 ]; then printf '%s\0' "$@" > $d/cmdline; else : > $d/cmdline; fi
}
# toproot: fp with /proc/stat (1 cpu + 2 cpus), meminfo, loadavg and a few processes
toproot() {
mkdir -p fp
printf 'cpu  1000 100 500 8000 200 50 25 0 0 0\ncpu0 600 60 300 4000 100 30 15 0 0 0\ncpu1 400 40 200 4000 100 20 10 0 0 0\nintr 1\n' > fp/stat
printf 'MemTotal:       16000000 kB\nMemFree:         4000000 kB\nMemShared:          1000 kB\nShmem:              2000 kB\nBuffers:          500000 kB\nCached:          2000000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nDirty:              1234 kB\nWriteback:            56 kB\nAnonPages:       3000000 kB\nMapped:           400000 kB\nSlab:             300000 kB\n' > fp/meminfo
printf '0.10 0.20 0.30 2/345 6789\n' > fp/loadavg
fakepid 1 0 init S 10 5 4000 0 /sbin/init splash
fakepid 20 1 bash S 100 50 30000 1 -bash
fakepid 300 20 sleeper R 5000 1000 123456 0 /usr/bin/sleeper 100 --flag
fakepid 4000 20 kthreadd S 0 0 0 0
fakepid 55555 300 worker D 20 20 9999999 0 /opt/app/worker one two
}
toproot
mount --bind fp /proc
timeout 20 bb top -bn1 -d 0.1 | head -4
EOS
## top with the options without a dash
export -f bb
unshare -rpfm --mount-proc bash <<'EOS'
fakeproc() {
printf 'cpu  100 5 50 1000 20 3 4 0 0 0\ncpu0 100 5 50 1000 20 3 4 0 0 0\nintr 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '   8       0 sda 12345 6789 1234567 8901 2345 6789 123456 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
mount --bind ds0 /proc/diskstats
}
fakeproc2() {
printf 'cpu  150 5 80 1100 25 3 6 0 0 0\ncpu0 150 5 80 1100 25 3 6 0 0 0\nintr 1\n' > st0
printf '5001.25 4001.00\n' > up0
printf '   8       0 sda 12445 6789 1235567 8901 2445 6789 123956 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
}
fakemp() {
printf 'cpu  300 10 150 3000 60 9 12 0 5 0\ncpu0 100 5 50 1000 20 3 4 0 2 0\ncpu1 200 5 100 2000 40 6 8 0 3 0\nintr 5000 1 2 3\nctxt 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        100        200   IO-APIC   1-edge      i8042\nNMI:          3          4   Non-maskable interrupts\n LOC:       1000       2000   Local timer interrupts\n' > intr0
mount --bind intr0 /proc/interrupts
printf '                    CPU0       CPU1\n          HI:          1          2\n       TIMER:        100        200\n      NET_RX:         10         20\n       SCHED:       5000       6000\n' > soft0
mount --bind soft0 /proc/softirqs
}
fakemp2() {
printf 'cpu  400 10 250 3200 70 12 18 0 5 0\ncpu0 150 5 90 1100 25 4 6 0 2 0\ncpu1 250 5 160 2100 45 8 12 0 3 0\nintr 5600 1 2 3\n' > st0
printf '5001.25 4001.00\n' > up0
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        150        260   IO-APIC   1-edge      i8042\nNMI:          5          6   Non-maskable interrupts\n LOC:       1500       2600   Local timer interrupts\n' > intr0
printf '                    CPU0       CPU1\n          HI:          2          3\n       TIMER:        150        260\n      NET_RX:         15         25\n       SCHED:       5300       6400\n' > soft0
}
fakemp3() {
printf 'cpu  500 10 300 3300 80 15 20 0 5 0\ncpu0 200 5 120 1150 30 5 7 0 2 0\ncpu1 300 5 180 2150 50 10 13 0 3 0\nintr 6000 1 2 3\n' > st0
printf '5002.25 4002.00\n' > up0
}
fakevm() {
printf 'cpu  100 10 50 1000 20 3 4 5 6 7\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 5000 1 2 3\nctxt 123456\nbtime 1\nprocesses 99\nprocs_running 3\nprocs_blocked 2\n' > st0
mount --bind st0 /proc/stat
printf 'nr_free_pages 1\npswpin 10\npswpout 20\npgpgin 3000\npgpgout 4000\npgfault 1\n' > vm0
mount --bind vm0 /proc/vmstat
printf 'MemTotal:       16000000 kB\nMemFree:         8000000 kB\nBuffers:           50000 kB\nCached:          3000000 kB\nSwapCached:            0 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nSReclaimable:     200000 kB\n' > mi0
mount --bind mi0 /proc/meminfo
}
fakevm2() {
printf 'cpu  200 20 100 1100 50 6 8 5 10 8\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 9000 1 2 3\nctxt 223456\nprocs_running 1\nprocs_blocked 0\n' > st0
printf 'nr_free_pages 1\npswpin 100\npswpout 220\npgpgin 93000\npgpgout 4400000\n' > vm0
printf 'MemTotal:       16000000 kB\nMemFree:         7000000 kB\nBuffers:           60000 kB\nCached:          3100000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1400000 kB\nSReclaimable:     300000 kB\n' > mi0
}
nmroot() {
mkdir -p fp/net fp/sys/fs
printf 'Linux version 6.1.0 (x@y) #1 SMP\n' > fp/version
printf 'cpu  1000 100 500 8000 200 50 25 0 0 0\ncpu0 1000 100 500 8000 200 50 25 0 0 0\nintr 123456 10 20 30\nctxt 987654\nbtime 1\nprocesses 4321\nprocs_running 1\n' > fp/stat
printf '0.10 0.20 0.30 2/345 6789\n' > fp/loadavg
printf 'Inter-|   Receive                                                |  Transmit\n face |bytes    packets errs drop fifo frame compressed multicast|bytes    packets errs drop fifo colls carrier compressed\n    lo: 1000000      100    0    0    0     0          0         0  1000000      100    0    0    0     0       0          0\n  eth0: 5000000    5000    0    0    0     0          0         0  2000000     2000    0    0    0     0       0          0\n' > fp/net/dev
printf 'MemTotal:       16000000 kB\nMemFree:         4000000 kB\nBuffers:          500000 kB\nCached:          2000000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nDirty:              1234 kB\nWriteback:            56 kB\nSlab:             300000 kB\n' > fp/meminfo
printf '   8       0 sda 100 0 2000 0 50 0 800 0 0 0 0\n   8       1 sda1 10 0 200 0 5 0 80 0 0 0 0\n   8       2 sda2 10 0 200 0 5 0 80 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n' > fp/diskstats
printf '3000\t0\t9000000\n' > fp/sys/fs/file-nr
}
# feedfifo FILE PREFIX N: FILE (in fp) becomes a FIFO that hands out PREFIX1.. PREFIXN, one per open
feedfifo() {
rm -f "fp/$1"
mkfifo "fp/$1"
( for i in $(seq 1 $3); do cat "$2$i" > "fp/$1"; sleep 0.05; done; sleep 30 ) &
}
# fakepid PID PPID COMM STATE UTIME STIME RSS CPU ARGS...: fp/PID with stat, cmdline, smaps
fakepid() {
d=fp/$1; mkdir -p $d
printf '%s (%s) %s %s 1 1 0 -1 0 0 0 0 0 %s %s 0 0 20 0 1 0 100 1000000 %s 0 0 0 0 0 0 0 0 0 0 0 0 0 17 %s 0 0 0 0 0\n' "$1" "$3" "$4" "$2" "$5" "$6" "$7" "$8" > $d/stat
shift 8
if [ $# -gt 0 ]; then printf '%s\0' "$@" > $d/cmdline; else : > $d/cmdline; fi
}
# toproot: fp with /proc/stat (1 cpu + 2 cpus), meminfo, loadavg and a few processes
toproot() {
mkdir -p fp
printf 'cpu  1000 100 500 8000 200 50 25 0 0 0\ncpu0 600 60 300 4000 100 30 15 0 0 0\ncpu1 400 40 200 4000 100 20 10 0 0 0\nintr 1\n' > fp/stat
printf 'MemTotal:       16000000 kB\nMemFree:         4000000 kB\nMemShared:          1000 kB\nShmem:              2000 kB\nBuffers:          500000 kB\nCached:          2000000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nDirty:              1234 kB\nWriteback:            56 kB\nAnonPages:       3000000 kB\nMapped:           400000 kB\nSlab:             300000 kB\n' > fp/meminfo
printf '0.10 0.20 0.30 2/345 6789\n' > fp/loadavg
fakepid 1 0 init S 10 5 4000 0 /sbin/init splash
fakepid 20 1 bash S 100 50 30000 1 -bash
fakepid 300 20 sleeper R 5000 1000 123456 0 /usr/bin/sleeper 100 --flag
fakepid 4000 20 kthreadd S 0 0 0 0
fakepid 55555 300 worker D 20 20 9999999 0 /opt/app/worker one two
}
toproot
mount --bind fp /proc
timeout 20 bb top bn1 d 0.1 | head -3
EOS
## top -b -n 1 separate arguments
export -f bb
unshare -rpfm --mount-proc bash <<'EOS'
fakeproc() {
printf 'cpu  100 5 50 1000 20 3 4 0 0 0\ncpu0 100 5 50 1000 20 3 4 0 0 0\nintr 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '   8       0 sda 12345 6789 1234567 8901 2345 6789 123456 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
mount --bind ds0 /proc/diskstats
}
fakeproc2() {
printf 'cpu  150 5 80 1100 25 3 6 0 0 0\ncpu0 150 5 80 1100 25 3 6 0 0 0\nintr 1\n' > st0
printf '5001.25 4001.00\n' > up0
printf '   8       0 sda 12445 6789 1235567 8901 2445 6789 123956 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
}
fakemp() {
printf 'cpu  300 10 150 3000 60 9 12 0 5 0\ncpu0 100 5 50 1000 20 3 4 0 2 0\ncpu1 200 5 100 2000 40 6 8 0 3 0\nintr 5000 1 2 3\nctxt 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        100        200   IO-APIC   1-edge      i8042\nNMI:          3          4   Non-maskable interrupts\n LOC:       1000       2000   Local timer interrupts\n' > intr0
mount --bind intr0 /proc/interrupts
printf '                    CPU0       CPU1\n          HI:          1          2\n       TIMER:        100        200\n      NET_RX:         10         20\n       SCHED:       5000       6000\n' > soft0
mount --bind soft0 /proc/softirqs
}
fakemp2() {
printf 'cpu  400 10 250 3200 70 12 18 0 5 0\ncpu0 150 5 90 1100 25 4 6 0 2 0\ncpu1 250 5 160 2100 45 8 12 0 3 0\nintr 5600 1 2 3\n' > st0
printf '5001.25 4001.00\n' > up0
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        150        260   IO-APIC   1-edge      i8042\nNMI:          5          6   Non-maskable interrupts\n LOC:       1500       2600   Local timer interrupts\n' > intr0
printf '                    CPU0       CPU1\n          HI:          2          3\n       TIMER:        150        260\n      NET_RX:         15         25\n       SCHED:       5300       6400\n' > soft0
}
fakemp3() {
printf 'cpu  500 10 300 3300 80 15 20 0 5 0\ncpu0 200 5 120 1150 30 5 7 0 2 0\ncpu1 300 5 180 2150 50 10 13 0 3 0\nintr 6000 1 2 3\n' > st0
printf '5002.25 4002.00\n' > up0
}
fakevm() {
printf 'cpu  100 10 50 1000 20 3 4 5 6 7\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 5000 1 2 3\nctxt 123456\nbtime 1\nprocesses 99\nprocs_running 3\nprocs_blocked 2\n' > st0
mount --bind st0 /proc/stat
printf 'nr_free_pages 1\npswpin 10\npswpout 20\npgpgin 3000\npgpgout 4000\npgfault 1\n' > vm0
mount --bind vm0 /proc/vmstat
printf 'MemTotal:       16000000 kB\nMemFree:         8000000 kB\nBuffers:           50000 kB\nCached:          3000000 kB\nSwapCached:            0 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nSReclaimable:     200000 kB\n' > mi0
mount --bind mi0 /proc/meminfo
}
fakevm2() {
printf 'cpu  200 20 100 1100 50 6 8 5 10 8\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 9000 1 2 3\nctxt 223456\nprocs_running 1\nprocs_blocked 0\n' > st0
printf 'nr_free_pages 1\npswpin 100\npswpout 220\npgpgin 93000\npgpgout 4400000\n' > vm0
printf 'MemTotal:       16000000 kB\nMemFree:         7000000 kB\nBuffers:           60000 kB\nCached:          3100000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1400000 kB\nSReclaimable:     300000 kB\n' > mi0
}
nmroot() {
mkdir -p fp/net fp/sys/fs
printf 'Linux version 6.1.0 (x@y) #1 SMP\n' > fp/version
printf 'cpu  1000 100 500 8000 200 50 25 0 0 0\ncpu0 1000 100 500 8000 200 50 25 0 0 0\nintr 123456 10 20 30\nctxt 987654\nbtime 1\nprocesses 4321\nprocs_running 1\n' > fp/stat
printf '0.10 0.20 0.30 2/345 6789\n' > fp/loadavg
printf 'Inter-|   Receive                                                |  Transmit\n face |bytes    packets errs drop fifo frame compressed multicast|bytes    packets errs drop fifo colls carrier compressed\n    lo: 1000000      100    0    0    0     0          0         0  1000000      100    0    0    0     0       0          0\n  eth0: 5000000    5000    0    0    0     0          0         0  2000000     2000    0    0    0     0       0          0\n' > fp/net/dev
printf 'MemTotal:       16000000 kB\nMemFree:         4000000 kB\nBuffers:          500000 kB\nCached:          2000000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nDirty:              1234 kB\nWriteback:            56 kB\nSlab:             300000 kB\n' > fp/meminfo
printf '   8       0 sda 100 0 2000 0 50 0 800 0 0 0 0\n   8       1 sda1 10 0 200 0 5 0 80 0 0 0 0\n   8       2 sda2 10 0 200 0 5 0 80 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n' > fp/diskstats
printf '3000\t0\t9000000\n' > fp/sys/fs/file-nr
}
# feedfifo FILE PREFIX N: FILE (in fp) becomes a FIFO that hands out PREFIX1.. PREFIXN, one per open
feedfifo() {
rm -f "fp/$1"
mkfifo "fp/$1"
( for i in $(seq 1 $3); do cat "$2$i" > "fp/$1"; sleep 0.05; done; sleep 30 ) &
}
# fakepid PID PPID COMM STATE UTIME STIME RSS CPU ARGS...: fp/PID with stat, cmdline, smaps
fakepid() {
d=fp/$1; mkdir -p $d
printf '%s (%s) %s %s 1 1 0 -1 0 0 0 0 0 %s %s 0 0 20 0 1 0 100 1000000 %s 0 0 0 0 0 0 0 0 0 0 0 0 0 17 %s 0 0 0 0 0\n' "$1" "$3" "$4" "$2" "$5" "$6" "$7" "$8" > $d/stat
shift 8
if [ $# -gt 0 ]; then printf '%s\0' "$@" > $d/cmdline; else : > $d/cmdline; fi
}
# toproot: fp with /proc/stat (1 cpu + 2 cpus), meminfo, loadavg and a few processes
toproot() {
mkdir -p fp
printf 'cpu  1000 100 500 8000 200 50 25 0 0 0\ncpu0 600 60 300 4000 100 30 15 0 0 0\ncpu1 400 40 200 4000 100 20 10 0 0 0\nintr 1\n' > fp/stat
printf 'MemTotal:       16000000 kB\nMemFree:         4000000 kB\nMemShared:          1000 kB\nShmem:              2000 kB\nBuffers:          500000 kB\nCached:          2000000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nDirty:              1234 kB\nWriteback:            56 kB\nAnonPages:       3000000 kB\nMapped:           400000 kB\nSlab:             300000 kB\n' > fp/meminfo
printf '0.10 0.20 0.30 2/345 6789\n' > fp/loadavg
fakepid 1 0 init S 10 5 4000 0 /sbin/init splash
fakepid 20 1 bash S 100 50 30000 1 -bash
fakepid 300 20 sleeper R 5000 1000 123456 0 /usr/bin/sleeper 100 --flag
fakepid 4000 20 kthreadd S 0 0 0 0
fakepid 55555 300 worker D 20 20 9999999 0 /opt/app/worker one two
}
toproot
mount --bind fp /proc
timeout 20 bb top -b -n 1 -d 0.1 | head -3
EOS
## top -d with a leading dash value
export -f bb
unshare -rpfm --mount-proc bash <<'EOS'
fakeproc() {
printf 'cpu  100 5 50 1000 20 3 4 0 0 0\ncpu0 100 5 50 1000 20 3 4 0 0 0\nintr 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '   8       0 sda 12345 6789 1234567 8901 2345 6789 123456 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
mount --bind ds0 /proc/diskstats
}
fakeproc2() {
printf 'cpu  150 5 80 1100 25 3 6 0 0 0\ncpu0 150 5 80 1100 25 3 6 0 0 0\nintr 1\n' > st0
printf '5001.25 4001.00\n' > up0
printf '   8       0 sda 12445 6789 1235567 8901 2445 6789 123956 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
}
fakemp() {
printf 'cpu  300 10 150 3000 60 9 12 0 5 0\ncpu0 100 5 50 1000 20 3 4 0 2 0\ncpu1 200 5 100 2000 40 6 8 0 3 0\nintr 5000 1 2 3\nctxt 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        100        200   IO-APIC   1-edge      i8042\nNMI:          3          4   Non-maskable interrupts\n LOC:       1000       2000   Local timer interrupts\n' > intr0
mount --bind intr0 /proc/interrupts
printf '                    CPU0       CPU1\n          HI:          1          2\n       TIMER:        100        200\n      NET_RX:         10         20\n       SCHED:       5000       6000\n' > soft0
mount --bind soft0 /proc/softirqs
}
fakemp2() {
printf 'cpu  400 10 250 3200 70 12 18 0 5 0\ncpu0 150 5 90 1100 25 4 6 0 2 0\ncpu1 250 5 160 2100 45 8 12 0 3 0\nintr 5600 1 2 3\n' > st0
printf '5001.25 4001.00\n' > up0
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        150        260   IO-APIC   1-edge      i8042\nNMI:          5          6   Non-maskable interrupts\n LOC:       1500       2600   Local timer interrupts\n' > intr0
printf '                    CPU0       CPU1\n          HI:          2          3\n       TIMER:        150        260\n      NET_RX:         15         25\n       SCHED:       5300       6400\n' > soft0
}
fakemp3() {
printf 'cpu  500 10 300 3300 80 15 20 0 5 0\ncpu0 200 5 120 1150 30 5 7 0 2 0\ncpu1 300 5 180 2150 50 10 13 0 3 0\nintr 6000 1 2 3\n' > st0
printf '5002.25 4002.00\n' > up0
}
fakevm() {
printf 'cpu  100 10 50 1000 20 3 4 5 6 7\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 5000 1 2 3\nctxt 123456\nbtime 1\nprocesses 99\nprocs_running 3\nprocs_blocked 2\n' > st0
mount --bind st0 /proc/stat
printf 'nr_free_pages 1\npswpin 10\npswpout 20\npgpgin 3000\npgpgout 4000\npgfault 1\n' > vm0
mount --bind vm0 /proc/vmstat
printf 'MemTotal:       16000000 kB\nMemFree:         8000000 kB\nBuffers:           50000 kB\nCached:          3000000 kB\nSwapCached:            0 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nSReclaimable:     200000 kB\n' > mi0
mount --bind mi0 /proc/meminfo
}
fakevm2() {
printf 'cpu  200 20 100 1100 50 6 8 5 10 8\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 9000 1 2 3\nctxt 223456\nprocs_running 1\nprocs_blocked 0\n' > st0
printf 'nr_free_pages 1\npswpin 100\npswpout 220\npgpgin 93000\npgpgout 4400000\n' > vm0
printf 'MemTotal:       16000000 kB\nMemFree:         7000000 kB\nBuffers:           60000 kB\nCached:          3100000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1400000 kB\nSReclaimable:     300000 kB\n' > mi0
}
nmroot() {
mkdir -p fp/net fp/sys/fs
printf 'Linux version 6.1.0 (x@y) #1 SMP\n' > fp/version
printf 'cpu  1000 100 500 8000 200 50 25 0 0 0\ncpu0 1000 100 500 8000 200 50 25 0 0 0\nintr 123456 10 20 30\nctxt 987654\nbtime 1\nprocesses 4321\nprocs_running 1\n' > fp/stat
printf '0.10 0.20 0.30 2/345 6789\n' > fp/loadavg
printf 'Inter-|   Receive                                                |  Transmit\n face |bytes    packets errs drop fifo frame compressed multicast|bytes    packets errs drop fifo colls carrier compressed\n    lo: 1000000      100    0    0    0     0          0         0  1000000      100    0    0    0     0       0          0\n  eth0: 5000000    5000    0    0    0     0          0         0  2000000     2000    0    0    0     0       0          0\n' > fp/net/dev
printf 'MemTotal:       16000000 kB\nMemFree:         4000000 kB\nBuffers:          500000 kB\nCached:          2000000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nDirty:              1234 kB\nWriteback:            56 kB\nSlab:             300000 kB\n' > fp/meminfo
printf '   8       0 sda 100 0 2000 0 50 0 800 0 0 0 0\n   8       1 sda1 10 0 200 0 5 0 80 0 0 0 0\n   8       2 sda2 10 0 200 0 5 0 80 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n' > fp/diskstats
printf '3000\t0\t9000000\n' > fp/sys/fs/file-nr
}
# feedfifo FILE PREFIX N: FILE (in fp) becomes a FIFO that hands out PREFIX1.. PREFIXN, one per open
feedfifo() {
rm -f "fp/$1"
mkfifo "fp/$1"
( for i in $(seq 1 $3); do cat "$2$i" > "fp/$1"; sleep 0.05; done; sleep 30 ) &
}
# fakepid PID PPID COMM STATE UTIME STIME RSS CPU ARGS...: fp/PID with stat, cmdline, smaps
fakepid() {
d=fp/$1; mkdir -p $d
printf '%s (%s) %s %s 1 1 0 -1 0 0 0 0 0 %s %s 0 0 20 0 1 0 100 1000000 %s 0 0 0 0 0 0 0 0 0 0 0 0 0 17 %s 0 0 0 0 0\n' "$1" "$3" "$4" "$2" "$5" "$6" "$7" "$8" > $d/stat
shift 8
if [ $# -gt 0 ]; then printf '%s\0' "$@" > $d/cmdline; else : > $d/cmdline; fi
}
# toproot: fp with /proc/stat (1 cpu + 2 cpus), meminfo, loadavg and a few processes
toproot() {
mkdir -p fp
printf 'cpu  1000 100 500 8000 200 50 25 0 0 0\ncpu0 600 60 300 4000 100 30 15 0 0 0\ncpu1 400 40 200 4000 100 20 10 0 0 0\nintr 1\n' > fp/stat
printf 'MemTotal:       16000000 kB\nMemFree:         4000000 kB\nMemShared:          1000 kB\nShmem:              2000 kB\nBuffers:          500000 kB\nCached:          2000000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nDirty:              1234 kB\nWriteback:            56 kB\nAnonPages:       3000000 kB\nMapped:           400000 kB\nSlab:             300000 kB\n' > fp/meminfo
printf '0.10 0.20 0.30 2/345 6789\n' > fp/loadavg
fakepid 1 0 init S 10 5 4000 0 /sbin/init splash
fakepid 20 1 bash S 100 50 30000 1 -bash
fakepid 300 20 sleeper R 5000 1000 123456 0 /usr/bin/sleeper 100 --flag
fakepid 4000 20 kthreadd S 0 0 0 0
fakepid 55555 300 worker D 20 20 9999999 0 /opt/app/worker one two
}
toproot
mount --bind fp /proc
timeout 20 bb top -bn1 -d -1 | head -3
EOS
## top -n 0 runs until killed (use timeout)
export -f bb
unshare -rpfm --mount-proc bash <<'EOS'
fakeproc() {
printf 'cpu  100 5 50 1000 20 3 4 0 0 0\ncpu0 100 5 50 1000 20 3 4 0 0 0\nintr 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '   8       0 sda 12345 6789 1234567 8901 2345 6789 123456 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
mount --bind ds0 /proc/diskstats
}
fakeproc2() {
printf 'cpu  150 5 80 1100 25 3 6 0 0 0\ncpu0 150 5 80 1100 25 3 6 0 0 0\nintr 1\n' > st0
printf '5001.25 4001.00\n' > up0
printf '   8       0 sda 12445 6789 1235567 8901 2445 6789 123956 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
}
fakemp() {
printf 'cpu  300 10 150 3000 60 9 12 0 5 0\ncpu0 100 5 50 1000 20 3 4 0 2 0\ncpu1 200 5 100 2000 40 6 8 0 3 0\nintr 5000 1 2 3\nctxt 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        100        200   IO-APIC   1-edge      i8042\nNMI:          3          4   Non-maskable interrupts\n LOC:       1000       2000   Local timer interrupts\n' > intr0
mount --bind intr0 /proc/interrupts
printf '                    CPU0       CPU1\n          HI:          1          2\n       TIMER:        100        200\n      NET_RX:         10         20\n       SCHED:       5000       6000\n' > soft0
mount --bind soft0 /proc/softirqs
}
fakemp2() {
printf 'cpu  400 10 250 3200 70 12 18 0 5 0\ncpu0 150 5 90 1100 25 4 6 0 2 0\ncpu1 250 5 160 2100 45 8 12 0 3 0\nintr 5600 1 2 3\n' > st0
printf '5001.25 4001.00\n' > up0
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        150        260   IO-APIC   1-edge      i8042\nNMI:          5          6   Non-maskable interrupts\n LOC:       1500       2600   Local timer interrupts\n' > intr0
printf '                    CPU0       CPU1\n          HI:          2          3\n       TIMER:        150        260\n      NET_RX:         15         25\n       SCHED:       5300       6400\n' > soft0
}
fakemp3() {
printf 'cpu  500 10 300 3300 80 15 20 0 5 0\ncpu0 200 5 120 1150 30 5 7 0 2 0\ncpu1 300 5 180 2150 50 10 13 0 3 0\nintr 6000 1 2 3\n' > st0
printf '5002.25 4002.00\n' > up0
}
fakevm() {
printf 'cpu  100 10 50 1000 20 3 4 5 6 7\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 5000 1 2 3\nctxt 123456\nbtime 1\nprocesses 99\nprocs_running 3\nprocs_blocked 2\n' > st0
mount --bind st0 /proc/stat
printf 'nr_free_pages 1\npswpin 10\npswpout 20\npgpgin 3000\npgpgout 4000\npgfault 1\n' > vm0
mount --bind vm0 /proc/vmstat
printf 'MemTotal:       16000000 kB\nMemFree:         8000000 kB\nBuffers:           50000 kB\nCached:          3000000 kB\nSwapCached:            0 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nSReclaimable:     200000 kB\n' > mi0
mount --bind mi0 /proc/meminfo
}
fakevm2() {
printf 'cpu  200 20 100 1100 50 6 8 5 10 8\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 9000 1 2 3\nctxt 223456\nprocs_running 1\nprocs_blocked 0\n' > st0
printf 'nr_free_pages 1\npswpin 100\npswpout 220\npgpgin 93000\npgpgout 4400000\n' > vm0
printf 'MemTotal:       16000000 kB\nMemFree:         7000000 kB\nBuffers:           60000 kB\nCached:          3100000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1400000 kB\nSReclaimable:     300000 kB\n' > mi0
}
nmroot() {
mkdir -p fp/net fp/sys/fs
printf 'Linux version 6.1.0 (x@y) #1 SMP\n' > fp/version
printf 'cpu  1000 100 500 8000 200 50 25 0 0 0\ncpu0 1000 100 500 8000 200 50 25 0 0 0\nintr 123456 10 20 30\nctxt 987654\nbtime 1\nprocesses 4321\nprocs_running 1\n' > fp/stat
printf '0.10 0.20 0.30 2/345 6789\n' > fp/loadavg
printf 'Inter-|   Receive                                                |  Transmit\n face |bytes    packets errs drop fifo frame compressed multicast|bytes    packets errs drop fifo colls carrier compressed\n    lo: 1000000      100    0    0    0     0          0         0  1000000      100    0    0    0     0       0          0\n  eth0: 5000000    5000    0    0    0     0          0         0  2000000     2000    0    0    0     0       0          0\n' > fp/net/dev
printf 'MemTotal:       16000000 kB\nMemFree:         4000000 kB\nBuffers:          500000 kB\nCached:          2000000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nDirty:              1234 kB\nWriteback:            56 kB\nSlab:             300000 kB\n' > fp/meminfo
printf '   8       0 sda 100 0 2000 0 50 0 800 0 0 0 0\n   8       1 sda1 10 0 200 0 5 0 80 0 0 0 0\n   8       2 sda2 10 0 200 0 5 0 80 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n' > fp/diskstats
printf '3000\t0\t9000000\n' > fp/sys/fs/file-nr
}
# feedfifo FILE PREFIX N: FILE (in fp) becomes a FIFO that hands out PREFIX1.. PREFIXN, one per open
feedfifo() {
rm -f "fp/$1"
mkfifo "fp/$1"
( for i in $(seq 1 $3); do cat "$2$i" > "fp/$1"; sleep 0.05; done; sleep 30 ) &
}
# fakepid PID PPID COMM STATE UTIME STIME RSS CPU ARGS...: fp/PID with stat, cmdline, smaps
fakepid() {
d=fp/$1; mkdir -p $d
printf '%s (%s) %s %s 1 1 0 -1 0 0 0 0 0 %s %s 0 0 20 0 1 0 100 1000000 %s 0 0 0 0 0 0 0 0 0 0 0 0 0 17 %s 0 0 0 0 0\n' "$1" "$3" "$4" "$2" "$5" "$6" "$7" "$8" > $d/stat
shift 8
if [ $# -gt 0 ]; then printf '%s\0' "$@" > $d/cmdline; else : > $d/cmdline; fi
}
# toproot: fp with /proc/stat (1 cpu + 2 cpus), meminfo, loadavg and a few processes
toproot() {
mkdir -p fp
printf 'cpu  1000 100 500 8000 200 50 25 0 0 0\ncpu0 600 60 300 4000 100 30 15 0 0 0\ncpu1 400 40 200 4000 100 20 10 0 0 0\nintr 1\n' > fp/stat
printf 'MemTotal:       16000000 kB\nMemFree:         4000000 kB\nMemShared:          1000 kB\nShmem:              2000 kB\nBuffers:          500000 kB\nCached:          2000000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nDirty:              1234 kB\nWriteback:            56 kB\nAnonPages:       3000000 kB\nMapped:           400000 kB\nSlab:             300000 kB\n' > fp/meminfo
printf '0.10 0.20 0.30 2/345 6789\n' > fp/loadavg
fakepid 1 0 init S 10 5 4000 0 /sbin/init splash
fakepid 20 1 bash S 100 50 30000 1 -bash
fakepid 300 20 sleeper R 5000 1000 123456 0 /usr/bin/sleeper 100 --flag
fakepid 4000 20 kthreadd S 0 0 0 0
fakepid 55555 300 worker D 20 20 9999999 0 /opt/app/worker one two
}
toproot
mount --bind fp /proc
timeout 1 bb top -b -n 0 -d 0.2 | head -3; echo "rc=$?"
EOS
## top bad -n
export -f bb
unshare -rpfm --mount-proc bash <<'EOS'
fakeproc() {
printf 'cpu  100 5 50 1000 20 3 4 0 0 0\ncpu0 100 5 50 1000 20 3 4 0 0 0\nintr 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '   8       0 sda 12345 6789 1234567 8901 2345 6789 123456 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
mount --bind ds0 /proc/diskstats
}
fakeproc2() {
printf 'cpu  150 5 80 1100 25 3 6 0 0 0\ncpu0 150 5 80 1100 25 3 6 0 0 0\nintr 1\n' > st0
printf '5001.25 4001.00\n' > up0
printf '   8       0 sda 12445 6789 1235567 8901 2445 6789 123956 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
}
fakemp() {
printf 'cpu  300 10 150 3000 60 9 12 0 5 0\ncpu0 100 5 50 1000 20 3 4 0 2 0\ncpu1 200 5 100 2000 40 6 8 0 3 0\nintr 5000 1 2 3\nctxt 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        100        200   IO-APIC   1-edge      i8042\nNMI:          3          4   Non-maskable interrupts\n LOC:       1000       2000   Local timer interrupts\n' > intr0
mount --bind intr0 /proc/interrupts
printf '                    CPU0       CPU1\n          HI:          1          2\n       TIMER:        100        200\n      NET_RX:         10         20\n       SCHED:       5000       6000\n' > soft0
mount --bind soft0 /proc/softirqs
}
fakemp2() {
printf 'cpu  400 10 250 3200 70 12 18 0 5 0\ncpu0 150 5 90 1100 25 4 6 0 2 0\ncpu1 250 5 160 2100 45 8 12 0 3 0\nintr 5600 1 2 3\n' > st0
printf '5001.25 4001.00\n' > up0
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        150        260   IO-APIC   1-edge      i8042\nNMI:          5          6   Non-maskable interrupts\n LOC:       1500       2600   Local timer interrupts\n' > intr0
printf '                    CPU0       CPU1\n          HI:          2          3\n       TIMER:        150        260\n      NET_RX:         15         25\n       SCHED:       5300       6400\n' > soft0
}
fakemp3() {
printf 'cpu  500 10 300 3300 80 15 20 0 5 0\ncpu0 200 5 120 1150 30 5 7 0 2 0\ncpu1 300 5 180 2150 50 10 13 0 3 0\nintr 6000 1 2 3\n' > st0
printf '5002.25 4002.00\n' > up0
}
fakevm() {
printf 'cpu  100 10 50 1000 20 3 4 5 6 7\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 5000 1 2 3\nctxt 123456\nbtime 1\nprocesses 99\nprocs_running 3\nprocs_blocked 2\n' > st0
mount --bind st0 /proc/stat
printf 'nr_free_pages 1\npswpin 10\npswpout 20\npgpgin 3000\npgpgout 4000\npgfault 1\n' > vm0
mount --bind vm0 /proc/vmstat
printf 'MemTotal:       16000000 kB\nMemFree:         8000000 kB\nBuffers:           50000 kB\nCached:          3000000 kB\nSwapCached:            0 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nSReclaimable:     200000 kB\n' > mi0
mount --bind mi0 /proc/meminfo
}
fakevm2() {
printf 'cpu  200 20 100 1100 50 6 8 5 10 8\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 9000 1 2 3\nctxt 223456\nprocs_running 1\nprocs_blocked 0\n' > st0
printf 'nr_free_pages 1\npswpin 100\npswpout 220\npgpgin 93000\npgpgout 4400000\n' > vm0
printf 'MemTotal:       16000000 kB\nMemFree:         7000000 kB\nBuffers:           60000 kB\nCached:          3100000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1400000 kB\nSReclaimable:     300000 kB\n' > mi0
}
nmroot() {
mkdir -p fp/net fp/sys/fs
printf 'Linux version 6.1.0 (x@y) #1 SMP\n' > fp/version
printf 'cpu  1000 100 500 8000 200 50 25 0 0 0\ncpu0 1000 100 500 8000 200 50 25 0 0 0\nintr 123456 10 20 30\nctxt 987654\nbtime 1\nprocesses 4321\nprocs_running 1\n' > fp/stat
printf '0.10 0.20 0.30 2/345 6789\n' > fp/loadavg
printf 'Inter-|   Receive                                                |  Transmit\n face |bytes    packets errs drop fifo frame compressed multicast|bytes    packets errs drop fifo colls carrier compressed\n    lo: 1000000      100    0    0    0     0          0         0  1000000      100    0    0    0     0       0          0\n  eth0: 5000000    5000    0    0    0     0          0         0  2000000     2000    0    0    0     0       0          0\n' > fp/net/dev
printf 'MemTotal:       16000000 kB\nMemFree:         4000000 kB\nBuffers:          500000 kB\nCached:          2000000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nDirty:              1234 kB\nWriteback:            56 kB\nSlab:             300000 kB\n' > fp/meminfo
printf '   8       0 sda 100 0 2000 0 50 0 800 0 0 0 0\n   8       1 sda1 10 0 200 0 5 0 80 0 0 0 0\n   8       2 sda2 10 0 200 0 5 0 80 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n' > fp/diskstats
printf '3000\t0\t9000000\n' > fp/sys/fs/file-nr
}
# feedfifo FILE PREFIX N: FILE (in fp) becomes a FIFO that hands out PREFIX1.. PREFIXN, one per open
feedfifo() {
rm -f "fp/$1"
mkfifo "fp/$1"
( for i in $(seq 1 $3); do cat "$2$i" > "fp/$1"; sleep 0.05; done; sleep 30 ) &
}
# fakepid PID PPID COMM STATE UTIME STIME RSS CPU ARGS...: fp/PID with stat, cmdline, smaps
fakepid() {
d=fp/$1; mkdir -p $d
printf '%s (%s) %s %s 1 1 0 -1 0 0 0 0 0 %s %s 0 0 20 0 1 0 100 1000000 %s 0 0 0 0 0 0 0 0 0 0 0 0 0 17 %s 0 0 0 0 0\n' "$1" "$3" "$4" "$2" "$5" "$6" "$7" "$8" > $d/stat
shift 8
if [ $# -gt 0 ]; then printf '%s\0' "$@" > $d/cmdline; else : > $d/cmdline; fi
}
# toproot: fp with /proc/stat (1 cpu + 2 cpus), meminfo, loadavg and a few processes
toproot() {
mkdir -p fp
printf 'cpu  1000 100 500 8000 200 50 25 0 0 0\ncpu0 600 60 300 4000 100 30 15 0 0 0\ncpu1 400 40 200 4000 100 20 10 0 0 0\nintr 1\n' > fp/stat
printf 'MemTotal:       16000000 kB\nMemFree:         4000000 kB\nMemShared:          1000 kB\nShmem:              2000 kB\nBuffers:          500000 kB\nCached:          2000000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nDirty:              1234 kB\nWriteback:            56 kB\nAnonPages:       3000000 kB\nMapped:           400000 kB\nSlab:             300000 kB\n' > fp/meminfo
printf '0.10 0.20 0.30 2/345 6789\n' > fp/loadavg
fakepid 1 0 init S 10 5 4000 0 /sbin/init splash
fakepid 20 1 bash S 100 50 30000 1 -bash
fakepid 300 20 sleeper R 5000 1000 123456 0 /usr/bin/sleeper 100 --flag
fakepid 4000 20 kthreadd S 0 0 0 0
fakepid 55555 300 worker D 20 20 9999999 0 /opt/app/worker one two
}
toproot
mount --bind fp /proc
timeout 20 bb top -bn x 2>&1; echo "rc=$?"
EOS
## top bad -d
export -f bb
unshare -rpfm --mount-proc bash <<'EOS'
fakeproc() {
printf 'cpu  100 5 50 1000 20 3 4 0 0 0\ncpu0 100 5 50 1000 20 3 4 0 0 0\nintr 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '   8       0 sda 12345 6789 1234567 8901 2345 6789 123456 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
mount --bind ds0 /proc/diskstats
}
fakeproc2() {
printf 'cpu  150 5 80 1100 25 3 6 0 0 0\ncpu0 150 5 80 1100 25 3 6 0 0 0\nintr 1\n' > st0
printf '5001.25 4001.00\n' > up0
printf '   8       0 sda 12445 6789 1235567 8901 2445 6789 123956 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
}
fakemp() {
printf 'cpu  300 10 150 3000 60 9 12 0 5 0\ncpu0 100 5 50 1000 20 3 4 0 2 0\ncpu1 200 5 100 2000 40 6 8 0 3 0\nintr 5000 1 2 3\nctxt 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        100        200   IO-APIC   1-edge      i8042\nNMI:          3          4   Non-maskable interrupts\n LOC:       1000       2000   Local timer interrupts\n' > intr0
mount --bind intr0 /proc/interrupts
printf '                    CPU0       CPU1\n          HI:          1          2\n       TIMER:        100        200\n      NET_RX:         10         20\n       SCHED:       5000       6000\n' > soft0
mount --bind soft0 /proc/softirqs
}
fakemp2() {
printf 'cpu  400 10 250 3200 70 12 18 0 5 0\ncpu0 150 5 90 1100 25 4 6 0 2 0\ncpu1 250 5 160 2100 45 8 12 0 3 0\nintr 5600 1 2 3\n' > st0
printf '5001.25 4001.00\n' > up0
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        150        260   IO-APIC   1-edge      i8042\nNMI:          5          6   Non-maskable interrupts\n LOC:       1500       2600   Local timer interrupts\n' > intr0
printf '                    CPU0       CPU1\n          HI:          2          3\n       TIMER:        150        260\n      NET_RX:         15         25\n       SCHED:       5300       6400\n' > soft0
}
fakemp3() {
printf 'cpu  500 10 300 3300 80 15 20 0 5 0\ncpu0 200 5 120 1150 30 5 7 0 2 0\ncpu1 300 5 180 2150 50 10 13 0 3 0\nintr 6000 1 2 3\n' > st0
printf '5002.25 4002.00\n' > up0
}
fakevm() {
printf 'cpu  100 10 50 1000 20 3 4 5 6 7\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 5000 1 2 3\nctxt 123456\nbtime 1\nprocesses 99\nprocs_running 3\nprocs_blocked 2\n' > st0
mount --bind st0 /proc/stat
printf 'nr_free_pages 1\npswpin 10\npswpout 20\npgpgin 3000\npgpgout 4000\npgfault 1\n' > vm0
mount --bind vm0 /proc/vmstat
printf 'MemTotal:       16000000 kB\nMemFree:         8000000 kB\nBuffers:           50000 kB\nCached:          3000000 kB\nSwapCached:            0 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nSReclaimable:     200000 kB\n' > mi0
mount --bind mi0 /proc/meminfo
}
fakevm2() {
printf 'cpu  200 20 100 1100 50 6 8 5 10 8\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 9000 1 2 3\nctxt 223456\nprocs_running 1\nprocs_blocked 0\n' > st0
printf 'nr_free_pages 1\npswpin 100\npswpout 220\npgpgin 93000\npgpgout 4400000\n' > vm0
printf 'MemTotal:       16000000 kB\nMemFree:         7000000 kB\nBuffers:           60000 kB\nCached:          3100000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1400000 kB\nSReclaimable:     300000 kB\n' > mi0
}
nmroot() {
mkdir -p fp/net fp/sys/fs
printf 'Linux version 6.1.0 (x@y) #1 SMP\n' > fp/version
printf 'cpu  1000 100 500 8000 200 50 25 0 0 0\ncpu0 1000 100 500 8000 200 50 25 0 0 0\nintr 123456 10 20 30\nctxt 987654\nbtime 1\nprocesses 4321\nprocs_running 1\n' > fp/stat
printf '0.10 0.20 0.30 2/345 6789\n' > fp/loadavg
printf 'Inter-|   Receive                                                |  Transmit\n face |bytes    packets errs drop fifo frame compressed multicast|bytes    packets errs drop fifo colls carrier compressed\n    lo: 1000000      100    0    0    0     0          0         0  1000000      100    0    0    0     0       0          0\n  eth0: 5000000    5000    0    0    0     0          0         0  2000000     2000    0    0    0     0       0          0\n' > fp/net/dev
printf 'MemTotal:       16000000 kB\nMemFree:         4000000 kB\nBuffers:          500000 kB\nCached:          2000000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nDirty:              1234 kB\nWriteback:            56 kB\nSlab:             300000 kB\n' > fp/meminfo
printf '   8       0 sda 100 0 2000 0 50 0 800 0 0 0 0\n   8       1 sda1 10 0 200 0 5 0 80 0 0 0 0\n   8       2 sda2 10 0 200 0 5 0 80 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n' > fp/diskstats
printf '3000\t0\t9000000\n' > fp/sys/fs/file-nr
}
# feedfifo FILE PREFIX N: FILE (in fp) becomes a FIFO that hands out PREFIX1.. PREFIXN, one per open
feedfifo() {
rm -f "fp/$1"
mkfifo "fp/$1"
( for i in $(seq 1 $3); do cat "$2$i" > "fp/$1"; sleep 0.05; done; sleep 30 ) &
}
# fakepid PID PPID COMM STATE UTIME STIME RSS CPU ARGS...: fp/PID with stat, cmdline, smaps
fakepid() {
d=fp/$1; mkdir -p $d
printf '%s (%s) %s %s 1 1 0 -1 0 0 0 0 0 %s %s 0 0 20 0 1 0 100 1000000 %s 0 0 0 0 0 0 0 0 0 0 0 0 0 17 %s 0 0 0 0 0\n' "$1" "$3" "$4" "$2" "$5" "$6" "$7" "$8" > $d/stat
shift 8
if [ $# -gt 0 ]; then printf '%s\0' "$@" > $d/cmdline; else : > $d/cmdline; fi
}
# toproot: fp with /proc/stat (1 cpu + 2 cpus), meminfo, loadavg and a few processes
toproot() {
mkdir -p fp
printf 'cpu  1000 100 500 8000 200 50 25 0 0 0\ncpu0 600 60 300 4000 100 30 15 0 0 0\ncpu1 400 40 200 4000 100 20 10 0 0 0\nintr 1\n' > fp/stat
printf 'MemTotal:       16000000 kB\nMemFree:         4000000 kB\nMemShared:          1000 kB\nShmem:              2000 kB\nBuffers:          500000 kB\nCached:          2000000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nDirty:              1234 kB\nWriteback:            56 kB\nAnonPages:       3000000 kB\nMapped:           400000 kB\nSlab:             300000 kB\n' > fp/meminfo
printf '0.10 0.20 0.30 2/345 6789\n' > fp/loadavg
fakepid 1 0 init S 10 5 4000 0 /sbin/init splash
fakepid 20 1 bash S 100 50 30000 1 -bash
fakepid 300 20 sleeper R 5000 1000 123456 0 /usr/bin/sleeper 100 --flag
fakepid 4000 20 kthreadd S 0 0 0 0
fakepid 55555 300 worker D 20 20 9999999 0 /opt/app/worker one two
}
toproot
mount --bind fp /proc
timeout 20 bb top -bn1 -d x 2>&1; echo "rc=$?"
EOS
## top bad option
export -f bb
unshare -rpfm --mount-proc bash <<'EOS'
fakeproc() {
printf 'cpu  100 5 50 1000 20 3 4 0 0 0\ncpu0 100 5 50 1000 20 3 4 0 0 0\nintr 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '   8       0 sda 12345 6789 1234567 8901 2345 6789 123456 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
mount --bind ds0 /proc/diskstats
}
fakeproc2() {
printf 'cpu  150 5 80 1100 25 3 6 0 0 0\ncpu0 150 5 80 1100 25 3 6 0 0 0\nintr 1\n' > st0
printf '5001.25 4001.00\n' > up0
printf '   8       0 sda 12445 6789 1235567 8901 2445 6789 123956 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
}
fakemp() {
printf 'cpu  300 10 150 3000 60 9 12 0 5 0\ncpu0 100 5 50 1000 20 3 4 0 2 0\ncpu1 200 5 100 2000 40 6 8 0 3 0\nintr 5000 1 2 3\nctxt 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        100        200   IO-APIC   1-edge      i8042\nNMI:          3          4   Non-maskable interrupts\n LOC:       1000       2000   Local timer interrupts\n' > intr0
mount --bind intr0 /proc/interrupts
printf '                    CPU0       CPU1\n          HI:          1          2\n       TIMER:        100        200\n      NET_RX:         10         20\n       SCHED:       5000       6000\n' > soft0
mount --bind soft0 /proc/softirqs
}
fakemp2() {
printf 'cpu  400 10 250 3200 70 12 18 0 5 0\ncpu0 150 5 90 1100 25 4 6 0 2 0\ncpu1 250 5 160 2100 45 8 12 0 3 0\nintr 5600 1 2 3\n' > st0
printf '5001.25 4001.00\n' > up0
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        150        260   IO-APIC   1-edge      i8042\nNMI:          5          6   Non-maskable interrupts\n LOC:       1500       2600   Local timer interrupts\n' > intr0
printf '                    CPU0       CPU1\n          HI:          2          3\n       TIMER:        150        260\n      NET_RX:         15         25\n       SCHED:       5300       6400\n' > soft0
}
fakemp3() {
printf 'cpu  500 10 300 3300 80 15 20 0 5 0\ncpu0 200 5 120 1150 30 5 7 0 2 0\ncpu1 300 5 180 2150 50 10 13 0 3 0\nintr 6000 1 2 3\n' > st0
printf '5002.25 4002.00\n' > up0
}
fakevm() {
printf 'cpu  100 10 50 1000 20 3 4 5 6 7\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 5000 1 2 3\nctxt 123456\nbtime 1\nprocesses 99\nprocs_running 3\nprocs_blocked 2\n' > st0
mount --bind st0 /proc/stat
printf 'nr_free_pages 1\npswpin 10\npswpout 20\npgpgin 3000\npgpgout 4000\npgfault 1\n' > vm0
mount --bind vm0 /proc/vmstat
printf 'MemTotal:       16000000 kB\nMemFree:         8000000 kB\nBuffers:           50000 kB\nCached:          3000000 kB\nSwapCached:            0 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nSReclaimable:     200000 kB\n' > mi0
mount --bind mi0 /proc/meminfo
}
fakevm2() {
printf 'cpu  200 20 100 1100 50 6 8 5 10 8\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 9000 1 2 3\nctxt 223456\nprocs_running 1\nprocs_blocked 0\n' > st0
printf 'nr_free_pages 1\npswpin 100\npswpout 220\npgpgin 93000\npgpgout 4400000\n' > vm0
printf 'MemTotal:       16000000 kB\nMemFree:         7000000 kB\nBuffers:           60000 kB\nCached:          3100000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1400000 kB\nSReclaimable:     300000 kB\n' > mi0
}
nmroot() {
mkdir -p fp/net fp/sys/fs
printf 'Linux version 6.1.0 (x@y) #1 SMP\n' > fp/version
printf 'cpu  1000 100 500 8000 200 50 25 0 0 0\ncpu0 1000 100 500 8000 200 50 25 0 0 0\nintr 123456 10 20 30\nctxt 987654\nbtime 1\nprocesses 4321\nprocs_running 1\n' > fp/stat
printf '0.10 0.20 0.30 2/345 6789\n' > fp/loadavg
printf 'Inter-|   Receive                                                |  Transmit\n face |bytes    packets errs drop fifo frame compressed multicast|bytes    packets errs drop fifo colls carrier compressed\n    lo: 1000000      100    0    0    0     0          0         0  1000000      100    0    0    0     0       0          0\n  eth0: 5000000    5000    0    0    0     0          0         0  2000000     2000    0    0    0     0       0          0\n' > fp/net/dev
printf 'MemTotal:       16000000 kB\nMemFree:         4000000 kB\nBuffers:          500000 kB\nCached:          2000000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nDirty:              1234 kB\nWriteback:            56 kB\nSlab:             300000 kB\n' > fp/meminfo
printf '   8       0 sda 100 0 2000 0 50 0 800 0 0 0 0\n   8       1 sda1 10 0 200 0 5 0 80 0 0 0 0\n   8       2 sda2 10 0 200 0 5 0 80 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n' > fp/diskstats
printf '3000\t0\t9000000\n' > fp/sys/fs/file-nr
}
# feedfifo FILE PREFIX N: FILE (in fp) becomes a FIFO that hands out PREFIX1.. PREFIXN, one per open
feedfifo() {
rm -f "fp/$1"
mkfifo "fp/$1"
( for i in $(seq 1 $3); do cat "$2$i" > "fp/$1"; sleep 0.05; done; sleep 30 ) &
}
# fakepid PID PPID COMM STATE UTIME STIME RSS CPU ARGS...: fp/PID with stat, cmdline, smaps
fakepid() {
d=fp/$1; mkdir -p $d
printf '%s (%s) %s %s 1 1 0 -1 0 0 0 0 0 %s %s 0 0 20 0 1 0 100 1000000 %s 0 0 0 0 0 0 0 0 0 0 0 0 0 17 %s 0 0 0 0 0\n' "$1" "$3" "$4" "$2" "$5" "$6" "$7" "$8" > $d/stat
shift 8
if [ $# -gt 0 ]; then printf '%s\0' "$@" > $d/cmdline; else : > $d/cmdline; fi
}
# toproot: fp with /proc/stat (1 cpu + 2 cpus), meminfo, loadavg and a few processes
toproot() {
mkdir -p fp
printf 'cpu  1000 100 500 8000 200 50 25 0 0 0\ncpu0 600 60 300 4000 100 30 15 0 0 0\ncpu1 400 40 200 4000 100 20 10 0 0 0\nintr 1\n' > fp/stat
printf 'MemTotal:       16000000 kB\nMemFree:         4000000 kB\nMemShared:          1000 kB\nShmem:              2000 kB\nBuffers:          500000 kB\nCached:          2000000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nDirty:              1234 kB\nWriteback:            56 kB\nAnonPages:       3000000 kB\nMapped:           400000 kB\nSlab:             300000 kB\n' > fp/meminfo
printf '0.10 0.20 0.30 2/345 6789\n' > fp/loadavg
fakepid 1 0 init S 10 5 4000 0 /sbin/init splash
fakepid 20 1 bash S 100 50 30000 1 -bash
fakepid 300 20 sleeper R 5000 1000 123456 0 /usr/bin/sleeper 100 --flag
fakepid 4000 20 kthreadd S 0 0 0 0
fakepid 55555 300 worker D 20 20 9999999 0 /opt/app/worker one two
}
toproot
mount --bind fp /proc
timeout 20 bb top -bq 2>&1 | head -2; echo "rc=$?"
EOS
## top -bn2 prints two screens
export -f bb
unshare -rpfm --mount-proc bash <<'EOS'
fakeproc() {
printf 'cpu  100 5 50 1000 20 3 4 0 0 0\ncpu0 100 5 50 1000 20 3 4 0 0 0\nintr 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '   8       0 sda 12345 6789 1234567 8901 2345 6789 123456 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
mount --bind ds0 /proc/diskstats
}
fakeproc2() {
printf 'cpu  150 5 80 1100 25 3 6 0 0 0\ncpu0 150 5 80 1100 25 3 6 0 0 0\nintr 1\n' > st0
printf '5001.25 4001.00\n' > up0
printf '   8       0 sda 12445 6789 1235567 8901 2445 6789 123956 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
}
fakemp() {
printf 'cpu  300 10 150 3000 60 9 12 0 5 0\ncpu0 100 5 50 1000 20 3 4 0 2 0\ncpu1 200 5 100 2000 40 6 8 0 3 0\nintr 5000 1 2 3\nctxt 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        100        200   IO-APIC   1-edge      i8042\nNMI:          3          4   Non-maskable interrupts\n LOC:       1000       2000   Local timer interrupts\n' > intr0
mount --bind intr0 /proc/interrupts
printf '                    CPU0       CPU1\n          HI:          1          2\n       TIMER:        100        200\n      NET_RX:         10         20\n       SCHED:       5000       6000\n' > soft0
mount --bind soft0 /proc/softirqs
}
fakemp2() {
printf 'cpu  400 10 250 3200 70 12 18 0 5 0\ncpu0 150 5 90 1100 25 4 6 0 2 0\ncpu1 250 5 160 2100 45 8 12 0 3 0\nintr 5600 1 2 3\n' > st0
printf '5001.25 4001.00\n' > up0
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        150        260   IO-APIC   1-edge      i8042\nNMI:          5          6   Non-maskable interrupts\n LOC:       1500       2600   Local timer interrupts\n' > intr0
printf '                    CPU0       CPU1\n          HI:          2          3\n       TIMER:        150        260\n      NET_RX:         15         25\n       SCHED:       5300       6400\n' > soft0
}
fakemp3() {
printf 'cpu  500 10 300 3300 80 15 20 0 5 0\ncpu0 200 5 120 1150 30 5 7 0 2 0\ncpu1 300 5 180 2150 50 10 13 0 3 0\nintr 6000 1 2 3\n' > st0
printf '5002.25 4002.00\n' > up0
}
fakevm() {
printf 'cpu  100 10 50 1000 20 3 4 5 6 7\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 5000 1 2 3\nctxt 123456\nbtime 1\nprocesses 99\nprocs_running 3\nprocs_blocked 2\n' > st0
mount --bind st0 /proc/stat
printf 'nr_free_pages 1\npswpin 10\npswpout 20\npgpgin 3000\npgpgout 4000\npgfault 1\n' > vm0
mount --bind vm0 /proc/vmstat
printf 'MemTotal:       16000000 kB\nMemFree:         8000000 kB\nBuffers:           50000 kB\nCached:          3000000 kB\nSwapCached:            0 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nSReclaimable:     200000 kB\n' > mi0
mount --bind mi0 /proc/meminfo
}
fakevm2() {
printf 'cpu  200 20 100 1100 50 6 8 5 10 8\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 9000 1 2 3\nctxt 223456\nprocs_running 1\nprocs_blocked 0\n' > st0
printf 'nr_free_pages 1\npswpin 100\npswpout 220\npgpgin 93000\npgpgout 4400000\n' > vm0
printf 'MemTotal:       16000000 kB\nMemFree:         7000000 kB\nBuffers:           60000 kB\nCached:          3100000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1400000 kB\nSReclaimable:     300000 kB\n' > mi0
}
nmroot() {
mkdir -p fp/net fp/sys/fs
printf 'Linux version 6.1.0 (x@y) #1 SMP\n' > fp/version
printf 'cpu  1000 100 500 8000 200 50 25 0 0 0\ncpu0 1000 100 500 8000 200 50 25 0 0 0\nintr 123456 10 20 30\nctxt 987654\nbtime 1\nprocesses 4321\nprocs_running 1\n' > fp/stat
printf '0.10 0.20 0.30 2/345 6789\n' > fp/loadavg
printf 'Inter-|   Receive                                                |  Transmit\n face |bytes    packets errs drop fifo frame compressed multicast|bytes    packets errs drop fifo colls carrier compressed\n    lo: 1000000      100    0    0    0     0          0         0  1000000      100    0    0    0     0       0          0\n  eth0: 5000000    5000    0    0    0     0          0         0  2000000     2000    0    0    0     0       0          0\n' > fp/net/dev
printf 'MemTotal:       16000000 kB\nMemFree:         4000000 kB\nBuffers:          500000 kB\nCached:          2000000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nDirty:              1234 kB\nWriteback:            56 kB\nSlab:             300000 kB\n' > fp/meminfo
printf '   8       0 sda 100 0 2000 0 50 0 800 0 0 0 0\n   8       1 sda1 10 0 200 0 5 0 80 0 0 0 0\n   8       2 sda2 10 0 200 0 5 0 80 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n' > fp/diskstats
printf '3000\t0\t9000000\n' > fp/sys/fs/file-nr
}
# feedfifo FILE PREFIX N: FILE (in fp) becomes a FIFO that hands out PREFIX1.. PREFIXN, one per open
feedfifo() {
rm -f "fp/$1"
mkfifo "fp/$1"
( for i in $(seq 1 $3); do cat "$2$i" > "fp/$1"; sleep 0.05; done; sleep 30 ) &
}
# fakepid PID PPID COMM STATE UTIME STIME RSS CPU ARGS...: fp/PID with stat, cmdline, smaps
fakepid() {
d=fp/$1; mkdir -p $d
printf '%s (%s) %s %s 1 1 0 -1 0 0 0 0 0 %s %s 0 0 20 0 1 0 100 1000000 %s 0 0 0 0 0 0 0 0 0 0 0 0 0 17 %s 0 0 0 0 0\n' "$1" "$3" "$4" "$2" "$5" "$6" "$7" "$8" > $d/stat
shift 8
if [ $# -gt 0 ]; then printf '%s\0' "$@" > $d/cmdline; else : > $d/cmdline; fi
}
# toproot: fp with /proc/stat (1 cpu + 2 cpus), meminfo, loadavg and a few processes
toproot() {
mkdir -p fp
printf 'cpu  1000 100 500 8000 200 50 25 0 0 0\ncpu0 600 60 300 4000 100 30 15 0 0 0\ncpu1 400 40 200 4000 100 20 10 0 0 0\nintr 1\n' > fp/stat
printf 'MemTotal:       16000000 kB\nMemFree:         4000000 kB\nMemShared:          1000 kB\nShmem:              2000 kB\nBuffers:          500000 kB\nCached:          2000000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nDirty:              1234 kB\nWriteback:            56 kB\nAnonPages:       3000000 kB\nMapped:           400000 kB\nSlab:             300000 kB\n' > fp/meminfo
printf '0.10 0.20 0.30 2/345 6789\n' > fp/loadavg
fakepid 1 0 init S 10 5 4000 0 /sbin/init splash
fakepid 20 1 bash S 100 50 30000 1 -bash
fakepid 300 20 sleeper R 5000 1000 123456 0 /usr/bin/sleeper 100 --flag
fakepid 4000 20 kthreadd S 0 0 0 0
fakepid 55555 300 worker D 20 20 9999999 0 /opt/app/worker one two
}
toproot
mount --bind fp /proc
timeout 20 bb top -bn2 -d 0.1 | grep -c "^Mem:"
EOS
## top with no processes
export -f bb
unshare -rpfm --mount-proc bash <<'EOS'
fakeproc() {
printf 'cpu  100 5 50 1000 20 3 4 0 0 0\ncpu0 100 5 50 1000 20 3 4 0 0 0\nintr 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '   8       0 sda 12345 6789 1234567 8901 2345 6789 123456 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
mount --bind ds0 /proc/diskstats
}
fakeproc2() {
printf 'cpu  150 5 80 1100 25 3 6 0 0 0\ncpu0 150 5 80 1100 25 3 6 0 0 0\nintr 1\n' > st0
printf '5001.25 4001.00\n' > up0
printf '   8       0 sda 12445 6789 1235567 8901 2445 6789 123956 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
}
fakemp() {
printf 'cpu  300 10 150 3000 60 9 12 0 5 0\ncpu0 100 5 50 1000 20 3 4 0 2 0\ncpu1 200 5 100 2000 40 6 8 0 3 0\nintr 5000 1 2 3\nctxt 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        100        200   IO-APIC   1-edge      i8042\nNMI:          3          4   Non-maskable interrupts\n LOC:       1000       2000   Local timer interrupts\n' > intr0
mount --bind intr0 /proc/interrupts
printf '                    CPU0       CPU1\n          HI:          1          2\n       TIMER:        100        200\n      NET_RX:         10         20\n       SCHED:       5000       6000\n' > soft0
mount --bind soft0 /proc/softirqs
}
fakemp2() {
printf 'cpu  400 10 250 3200 70 12 18 0 5 0\ncpu0 150 5 90 1100 25 4 6 0 2 0\ncpu1 250 5 160 2100 45 8 12 0 3 0\nintr 5600 1 2 3\n' > st0
printf '5001.25 4001.00\n' > up0
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        150        260   IO-APIC   1-edge      i8042\nNMI:          5          6   Non-maskable interrupts\n LOC:       1500       2600   Local timer interrupts\n' > intr0
printf '                    CPU0       CPU1\n          HI:          2          3\n       TIMER:        150        260\n      NET_RX:         15         25\n       SCHED:       5300       6400\n' > soft0
}
fakemp3() {
printf 'cpu  500 10 300 3300 80 15 20 0 5 0\ncpu0 200 5 120 1150 30 5 7 0 2 0\ncpu1 300 5 180 2150 50 10 13 0 3 0\nintr 6000 1 2 3\n' > st0
printf '5002.25 4002.00\n' > up0
}
fakevm() {
printf 'cpu  100 10 50 1000 20 3 4 5 6 7\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 5000 1 2 3\nctxt 123456\nbtime 1\nprocesses 99\nprocs_running 3\nprocs_blocked 2\n' > st0
mount --bind st0 /proc/stat
printf 'nr_free_pages 1\npswpin 10\npswpout 20\npgpgin 3000\npgpgout 4000\npgfault 1\n' > vm0
mount --bind vm0 /proc/vmstat
printf 'MemTotal:       16000000 kB\nMemFree:         8000000 kB\nBuffers:           50000 kB\nCached:          3000000 kB\nSwapCached:            0 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nSReclaimable:     200000 kB\n' > mi0
mount --bind mi0 /proc/meminfo
}
fakevm2() {
printf 'cpu  200 20 100 1100 50 6 8 5 10 8\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 9000 1 2 3\nctxt 223456\nprocs_running 1\nprocs_blocked 0\n' > st0
printf 'nr_free_pages 1\npswpin 100\npswpout 220\npgpgin 93000\npgpgout 4400000\n' > vm0
printf 'MemTotal:       16000000 kB\nMemFree:         7000000 kB\nBuffers:           60000 kB\nCached:          3100000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1400000 kB\nSReclaimable:     300000 kB\n' > mi0
}
nmroot() {
mkdir -p fp/net fp/sys/fs
printf 'Linux version 6.1.0 (x@y) #1 SMP\n' > fp/version
printf 'cpu  1000 100 500 8000 200 50 25 0 0 0\ncpu0 1000 100 500 8000 200 50 25 0 0 0\nintr 123456 10 20 30\nctxt 987654\nbtime 1\nprocesses 4321\nprocs_running 1\n' > fp/stat
printf '0.10 0.20 0.30 2/345 6789\n' > fp/loadavg
printf 'Inter-|   Receive                                                |  Transmit\n face |bytes    packets errs drop fifo frame compressed multicast|bytes    packets errs drop fifo colls carrier compressed\n    lo: 1000000      100    0    0    0     0          0         0  1000000      100    0    0    0     0       0          0\n  eth0: 5000000    5000    0    0    0     0          0         0  2000000     2000    0    0    0     0       0          0\n' > fp/net/dev
printf 'MemTotal:       16000000 kB\nMemFree:         4000000 kB\nBuffers:          500000 kB\nCached:          2000000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nDirty:              1234 kB\nWriteback:            56 kB\nSlab:             300000 kB\n' > fp/meminfo
printf '   8       0 sda 100 0 2000 0 50 0 800 0 0 0 0\n   8       1 sda1 10 0 200 0 5 0 80 0 0 0 0\n   8       2 sda2 10 0 200 0 5 0 80 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n' > fp/diskstats
printf '3000\t0\t9000000\n' > fp/sys/fs/file-nr
}
# feedfifo FILE PREFIX N: FILE (in fp) becomes a FIFO that hands out PREFIX1.. PREFIXN, one per open
feedfifo() {
rm -f "fp/$1"
mkfifo "fp/$1"
( for i in $(seq 1 $3); do cat "$2$i" > "fp/$1"; sleep 0.05; done; sleep 30 ) &
}
# fakepid PID PPID COMM STATE UTIME STIME RSS CPU ARGS...: fp/PID with stat, cmdline, smaps
fakepid() {
d=fp/$1; mkdir -p $d
printf '%s (%s) %s %s 1 1 0 -1 0 0 0 0 0 %s %s 0 0 20 0 1 0 100 1000000 %s 0 0 0 0 0 0 0 0 0 0 0 0 0 17 %s 0 0 0 0 0\n' "$1" "$3" "$4" "$2" "$5" "$6" "$7" "$8" > $d/stat
shift 8
if [ $# -gt 0 ]; then printf '%s\0' "$@" > $d/cmdline; else : > $d/cmdline; fi
}
# toproot: fp with /proc/stat (1 cpu + 2 cpus), meminfo, loadavg and a few processes
toproot() {
mkdir -p fp
printf 'cpu  1000 100 500 8000 200 50 25 0 0 0\ncpu0 600 60 300 4000 100 30 15 0 0 0\ncpu1 400 40 200 4000 100 20 10 0 0 0\nintr 1\n' > fp/stat
printf 'MemTotal:       16000000 kB\nMemFree:         4000000 kB\nMemShared:          1000 kB\nShmem:              2000 kB\nBuffers:          500000 kB\nCached:          2000000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nDirty:              1234 kB\nWriteback:            56 kB\nAnonPages:       3000000 kB\nMapped:           400000 kB\nSlab:             300000 kB\n' > fp/meminfo
printf '0.10 0.20 0.30 2/345 6789\n' > fp/loadavg
fakepid 1 0 init S 10 5 4000 0 /sbin/init splash
fakepid 20 1 bash S 100 50 30000 1 -bash
fakepid 300 20 sleeper R 5000 1000 123456 0 /usr/bin/sleeper 100 --flag
fakepid 4000 20 kthreadd S 0 0 0 0
fakepid 55555 300 worker D 20 20 9999999 0 /opt/app/worker one two
}
toproot
rm -rf fp/1 fp/20 fp/300 fp/4000 fp/55555
mount --bind fp /proc
timeout 20 bb top -bn1 -d 0.1 2>&1; echo "rc=$?"
EOS
## top missing /proc/stat
export -f bb
unshare -rpfm --mount-proc bash <<'EOS'
fakeproc() {
printf 'cpu  100 5 50 1000 20 3 4 0 0 0\ncpu0 100 5 50 1000 20 3 4 0 0 0\nintr 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '   8       0 sda 12345 6789 1234567 8901 2345 6789 123456 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
mount --bind ds0 /proc/diskstats
}
fakeproc2() {
printf 'cpu  150 5 80 1100 25 3 6 0 0 0\ncpu0 150 5 80 1100 25 3 6 0 0 0\nintr 1\n' > st0
printf '5001.25 4001.00\n' > up0
printf '   8       0 sda 12445 6789 1235567 8901 2445 6789 123956 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
}
fakemp() {
printf 'cpu  300 10 150 3000 60 9 12 0 5 0\ncpu0 100 5 50 1000 20 3 4 0 2 0\ncpu1 200 5 100 2000 40 6 8 0 3 0\nintr 5000 1 2 3\nctxt 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        100        200   IO-APIC   1-edge      i8042\nNMI:          3          4   Non-maskable interrupts\n LOC:       1000       2000   Local timer interrupts\n' > intr0
mount --bind intr0 /proc/interrupts
printf '                    CPU0       CPU1\n          HI:          1          2\n       TIMER:        100        200\n      NET_RX:         10         20\n       SCHED:       5000       6000\n' > soft0
mount --bind soft0 /proc/softirqs
}
fakemp2() {
printf 'cpu  400 10 250 3200 70 12 18 0 5 0\ncpu0 150 5 90 1100 25 4 6 0 2 0\ncpu1 250 5 160 2100 45 8 12 0 3 0\nintr 5600 1 2 3\n' > st0
printf '5001.25 4001.00\n' > up0
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        150        260   IO-APIC   1-edge      i8042\nNMI:          5          6   Non-maskable interrupts\n LOC:       1500       2600   Local timer interrupts\n' > intr0
printf '                    CPU0       CPU1\n          HI:          2          3\n       TIMER:        150        260\n      NET_RX:         15         25\n       SCHED:       5300       6400\n' > soft0
}
fakemp3() {
printf 'cpu  500 10 300 3300 80 15 20 0 5 0\ncpu0 200 5 120 1150 30 5 7 0 2 0\ncpu1 300 5 180 2150 50 10 13 0 3 0\nintr 6000 1 2 3\n' > st0
printf '5002.25 4002.00\n' > up0
}
fakevm() {
printf 'cpu  100 10 50 1000 20 3 4 5 6 7\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 5000 1 2 3\nctxt 123456\nbtime 1\nprocesses 99\nprocs_running 3\nprocs_blocked 2\n' > st0
mount --bind st0 /proc/stat
printf 'nr_free_pages 1\npswpin 10\npswpout 20\npgpgin 3000\npgpgout 4000\npgfault 1\n' > vm0
mount --bind vm0 /proc/vmstat
printf 'MemTotal:       16000000 kB\nMemFree:         8000000 kB\nBuffers:           50000 kB\nCached:          3000000 kB\nSwapCached:            0 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nSReclaimable:     200000 kB\n' > mi0
mount --bind mi0 /proc/meminfo
}
fakevm2() {
printf 'cpu  200 20 100 1100 50 6 8 5 10 8\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 9000 1 2 3\nctxt 223456\nprocs_running 1\nprocs_blocked 0\n' > st0
printf 'nr_free_pages 1\npswpin 100\npswpout 220\npgpgin 93000\npgpgout 4400000\n' > vm0
printf 'MemTotal:       16000000 kB\nMemFree:         7000000 kB\nBuffers:           60000 kB\nCached:          3100000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1400000 kB\nSReclaimable:     300000 kB\n' > mi0
}
nmroot() {
mkdir -p fp/net fp/sys/fs
printf 'Linux version 6.1.0 (x@y) #1 SMP\n' > fp/version
printf 'cpu  1000 100 500 8000 200 50 25 0 0 0\ncpu0 1000 100 500 8000 200 50 25 0 0 0\nintr 123456 10 20 30\nctxt 987654\nbtime 1\nprocesses 4321\nprocs_running 1\n' > fp/stat
printf '0.10 0.20 0.30 2/345 6789\n' > fp/loadavg
printf 'Inter-|   Receive                                                |  Transmit\n face |bytes    packets errs drop fifo frame compressed multicast|bytes    packets errs drop fifo colls carrier compressed\n    lo: 1000000      100    0    0    0     0          0         0  1000000      100    0    0    0     0       0          0\n  eth0: 5000000    5000    0    0    0     0          0         0  2000000     2000    0    0    0     0       0          0\n' > fp/net/dev
printf 'MemTotal:       16000000 kB\nMemFree:         4000000 kB\nBuffers:          500000 kB\nCached:          2000000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nDirty:              1234 kB\nWriteback:            56 kB\nSlab:             300000 kB\n' > fp/meminfo
printf '   8       0 sda 100 0 2000 0 50 0 800 0 0 0 0\n   8       1 sda1 10 0 200 0 5 0 80 0 0 0 0\n   8       2 sda2 10 0 200 0 5 0 80 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n' > fp/diskstats
printf '3000\t0\t9000000\n' > fp/sys/fs/file-nr
}
# feedfifo FILE PREFIX N: FILE (in fp) becomes a FIFO that hands out PREFIX1.. PREFIXN, one per open
feedfifo() {
rm -f "fp/$1"
mkfifo "fp/$1"
( for i in $(seq 1 $3); do cat "$2$i" > "fp/$1"; sleep 0.05; done; sleep 30 ) &
}
# fakepid PID PPID COMM STATE UTIME STIME RSS CPU ARGS...: fp/PID with stat, cmdline, smaps
fakepid() {
d=fp/$1; mkdir -p $d
printf '%s (%s) %s %s 1 1 0 -1 0 0 0 0 0 %s %s 0 0 20 0 1 0 100 1000000 %s 0 0 0 0 0 0 0 0 0 0 0 0 0 17 %s 0 0 0 0 0\n' "$1" "$3" "$4" "$2" "$5" "$6" "$7" "$8" > $d/stat
shift 8
if [ $# -gt 0 ]; then printf '%s\0' "$@" > $d/cmdline; else : > $d/cmdline; fi
}
# toproot: fp with /proc/stat (1 cpu + 2 cpus), meminfo, loadavg and a few processes
toproot() {
mkdir -p fp
printf 'cpu  1000 100 500 8000 200 50 25 0 0 0\ncpu0 600 60 300 4000 100 30 15 0 0 0\ncpu1 400 40 200 4000 100 20 10 0 0 0\nintr 1\n' > fp/stat
printf 'MemTotal:       16000000 kB\nMemFree:         4000000 kB\nMemShared:          1000 kB\nShmem:              2000 kB\nBuffers:          500000 kB\nCached:          2000000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nDirty:              1234 kB\nWriteback:            56 kB\nAnonPages:       3000000 kB\nMapped:           400000 kB\nSlab:             300000 kB\n' > fp/meminfo
printf '0.10 0.20 0.30 2/345 6789\n' > fp/loadavg
fakepid 1 0 init S 10 5 4000 0 /sbin/init splash
fakepid 20 1 bash S 100 50 30000 1 -bash
fakepid 300 20 sleeper R 5000 1000 123456 0 /usr/bin/sleeper 100 --flag
fakepid 4000 20 kthreadd S 0 0 0 0
fakepid 55555 300 worker D 20 20 9999999 0 /opt/app/worker one two
}
toproot
rm fp/stat
mount --bind fp /proc
timeout 20 bb top -bn1 -d 0.1 2>&1 | head -3; echo "rc=$?"
EOS
## top short /proc/stat
export -f bb
unshare -rpfm --mount-proc bash <<'EOS'
fakeproc() {
printf 'cpu  100 5 50 1000 20 3 4 0 0 0\ncpu0 100 5 50 1000 20 3 4 0 0 0\nintr 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '   8       0 sda 12345 6789 1234567 8901 2345 6789 123456 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
mount --bind ds0 /proc/diskstats
}
fakeproc2() {
printf 'cpu  150 5 80 1100 25 3 6 0 0 0\ncpu0 150 5 80 1100 25 3 6 0 0 0\nintr 1\n' > st0
printf '5001.25 4001.00\n' > up0
printf '   8       0 sda 12445 6789 1235567 8901 2445 6789 123956 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
}
fakemp() {
printf 'cpu  300 10 150 3000 60 9 12 0 5 0\ncpu0 100 5 50 1000 20 3 4 0 2 0\ncpu1 200 5 100 2000 40 6 8 0 3 0\nintr 5000 1 2 3\nctxt 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        100        200   IO-APIC   1-edge      i8042\nNMI:          3          4   Non-maskable interrupts\n LOC:       1000       2000   Local timer interrupts\n' > intr0
mount --bind intr0 /proc/interrupts
printf '                    CPU0       CPU1\n          HI:          1          2\n       TIMER:        100        200\n      NET_RX:         10         20\n       SCHED:       5000       6000\n' > soft0
mount --bind soft0 /proc/softirqs
}
fakemp2() {
printf 'cpu  400 10 250 3200 70 12 18 0 5 0\ncpu0 150 5 90 1100 25 4 6 0 2 0\ncpu1 250 5 160 2100 45 8 12 0 3 0\nintr 5600 1 2 3\n' > st0
printf '5001.25 4001.00\n' > up0
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        150        260   IO-APIC   1-edge      i8042\nNMI:          5          6   Non-maskable interrupts\n LOC:       1500       2600   Local timer interrupts\n' > intr0
printf '                    CPU0       CPU1\n          HI:          2          3\n       TIMER:        150        260\n      NET_RX:         15         25\n       SCHED:       5300       6400\n' > soft0
}
fakemp3() {
printf 'cpu  500 10 300 3300 80 15 20 0 5 0\ncpu0 200 5 120 1150 30 5 7 0 2 0\ncpu1 300 5 180 2150 50 10 13 0 3 0\nintr 6000 1 2 3\n' > st0
printf '5002.25 4002.00\n' > up0
}
fakevm() {
printf 'cpu  100 10 50 1000 20 3 4 5 6 7\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 5000 1 2 3\nctxt 123456\nbtime 1\nprocesses 99\nprocs_running 3\nprocs_blocked 2\n' > st0
mount --bind st0 /proc/stat
printf 'nr_free_pages 1\npswpin 10\npswpout 20\npgpgin 3000\npgpgout 4000\npgfault 1\n' > vm0
mount --bind vm0 /proc/vmstat
printf 'MemTotal:       16000000 kB\nMemFree:         8000000 kB\nBuffers:           50000 kB\nCached:          3000000 kB\nSwapCached:            0 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nSReclaimable:     200000 kB\n' > mi0
mount --bind mi0 /proc/meminfo
}
fakevm2() {
printf 'cpu  200 20 100 1100 50 6 8 5 10 8\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 9000 1 2 3\nctxt 223456\nprocs_running 1\nprocs_blocked 0\n' > st0
printf 'nr_free_pages 1\npswpin 100\npswpout 220\npgpgin 93000\npgpgout 4400000\n' > vm0
printf 'MemTotal:       16000000 kB\nMemFree:         7000000 kB\nBuffers:           60000 kB\nCached:          3100000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1400000 kB\nSReclaimable:     300000 kB\n' > mi0
}
nmroot() {
mkdir -p fp/net fp/sys/fs
printf 'Linux version 6.1.0 (x@y) #1 SMP\n' > fp/version
printf 'cpu  1000 100 500 8000 200 50 25 0 0 0\ncpu0 1000 100 500 8000 200 50 25 0 0 0\nintr 123456 10 20 30\nctxt 987654\nbtime 1\nprocesses 4321\nprocs_running 1\n' > fp/stat
printf '0.10 0.20 0.30 2/345 6789\n' > fp/loadavg
printf 'Inter-|   Receive                                                |  Transmit\n face |bytes    packets errs drop fifo frame compressed multicast|bytes    packets errs drop fifo colls carrier compressed\n    lo: 1000000      100    0    0    0     0          0         0  1000000      100    0    0    0     0       0          0\n  eth0: 5000000    5000    0    0    0     0          0         0  2000000     2000    0    0    0     0       0          0\n' > fp/net/dev
printf 'MemTotal:       16000000 kB\nMemFree:         4000000 kB\nBuffers:          500000 kB\nCached:          2000000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nDirty:              1234 kB\nWriteback:            56 kB\nSlab:             300000 kB\n' > fp/meminfo
printf '   8       0 sda 100 0 2000 0 50 0 800 0 0 0 0\n   8       1 sda1 10 0 200 0 5 0 80 0 0 0 0\n   8       2 sda2 10 0 200 0 5 0 80 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n' > fp/diskstats
printf '3000\t0\t9000000\n' > fp/sys/fs/file-nr
}
# feedfifo FILE PREFIX N: FILE (in fp) becomes a FIFO that hands out PREFIX1.. PREFIXN, one per open
feedfifo() {
rm -f "fp/$1"
mkfifo "fp/$1"
( for i in $(seq 1 $3); do cat "$2$i" > "fp/$1"; sleep 0.05; done; sleep 30 ) &
}
# fakepid PID PPID COMM STATE UTIME STIME RSS CPU ARGS...: fp/PID with stat, cmdline, smaps
fakepid() {
d=fp/$1; mkdir -p $d
printf '%s (%s) %s %s 1 1 0 -1 0 0 0 0 0 %s %s 0 0 20 0 1 0 100 1000000 %s 0 0 0 0 0 0 0 0 0 0 0 0 0 17 %s 0 0 0 0 0\n' "$1" "$3" "$4" "$2" "$5" "$6" "$7" "$8" > $d/stat
shift 8
if [ $# -gt 0 ]; then printf '%s\0' "$@" > $d/cmdline; else : > $d/cmdline; fi
}
# toproot: fp with /proc/stat (1 cpu + 2 cpus), meminfo, loadavg and a few processes
toproot() {
mkdir -p fp
printf 'cpu  1000 100 500 8000 200 50 25 0 0 0\ncpu0 600 60 300 4000 100 30 15 0 0 0\ncpu1 400 40 200 4000 100 20 10 0 0 0\nintr 1\n' > fp/stat
printf 'MemTotal:       16000000 kB\nMemFree:         4000000 kB\nMemShared:          1000 kB\nShmem:              2000 kB\nBuffers:          500000 kB\nCached:          2000000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nDirty:              1234 kB\nWriteback:            56 kB\nAnonPages:       3000000 kB\nMapped:           400000 kB\nSlab:             300000 kB\n' > fp/meminfo
printf '0.10 0.20 0.30 2/345 6789\n' > fp/loadavg
fakepid 1 0 init S 10 5 4000 0 /sbin/init splash
fakepid 20 1 bash S 100 50 30000 1 -bash
fakepid 300 20 sleeper R 5000 1000 123456 0 /usr/bin/sleeper 100 --flag
fakepid 4000 20 kthreadd S 0 0 0 0
fakepid 55555 300 worker D 20 20 9999999 0 /opt/app/worker one two
}
toproot
printf 'cpu 1 2 3\n' > fp/stat
mount --bind fp /proc
timeout 20 bb top -bn1 -d 0.1 2>&1 | head -3; echo "rc=$?"
EOS
## top old style /proc/stat with 4 values
export -f bb
unshare -rpfm --mount-proc bash <<'EOS'
fakeproc() {
printf 'cpu  100 5 50 1000 20 3 4 0 0 0\ncpu0 100 5 50 1000 20 3 4 0 0 0\nintr 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '   8       0 sda 12345 6789 1234567 8901 2345 6789 123456 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
mount --bind ds0 /proc/diskstats
}
fakeproc2() {
printf 'cpu  150 5 80 1100 25 3 6 0 0 0\ncpu0 150 5 80 1100 25 3 6 0 0 0\nintr 1\n' > st0
printf '5001.25 4001.00\n' > up0
printf '   8       0 sda 12445 6789 1235567 8901 2445 6789 123956 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
}
fakemp() {
printf 'cpu  300 10 150 3000 60 9 12 0 5 0\ncpu0 100 5 50 1000 20 3 4 0 2 0\ncpu1 200 5 100 2000 40 6 8 0 3 0\nintr 5000 1 2 3\nctxt 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        100        200   IO-APIC   1-edge      i8042\nNMI:          3          4   Non-maskable interrupts\n LOC:       1000       2000   Local timer interrupts\n' > intr0
mount --bind intr0 /proc/interrupts
printf '                    CPU0       CPU1\n          HI:          1          2\n       TIMER:        100        200\n      NET_RX:         10         20\n       SCHED:       5000       6000\n' > soft0
mount --bind soft0 /proc/softirqs
}
fakemp2() {
printf 'cpu  400 10 250 3200 70 12 18 0 5 0\ncpu0 150 5 90 1100 25 4 6 0 2 0\ncpu1 250 5 160 2100 45 8 12 0 3 0\nintr 5600 1 2 3\n' > st0
printf '5001.25 4001.00\n' > up0
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        150        260   IO-APIC   1-edge      i8042\nNMI:          5          6   Non-maskable interrupts\n LOC:       1500       2600   Local timer interrupts\n' > intr0
printf '                    CPU0       CPU1\n          HI:          2          3\n       TIMER:        150        260\n      NET_RX:         15         25\n       SCHED:       5300       6400\n' > soft0
}
fakemp3() {
printf 'cpu  500 10 300 3300 80 15 20 0 5 0\ncpu0 200 5 120 1150 30 5 7 0 2 0\ncpu1 300 5 180 2150 50 10 13 0 3 0\nintr 6000 1 2 3\n' > st0
printf '5002.25 4002.00\n' > up0
}
fakevm() {
printf 'cpu  100 10 50 1000 20 3 4 5 6 7\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 5000 1 2 3\nctxt 123456\nbtime 1\nprocesses 99\nprocs_running 3\nprocs_blocked 2\n' > st0
mount --bind st0 /proc/stat
printf 'nr_free_pages 1\npswpin 10\npswpout 20\npgpgin 3000\npgpgout 4000\npgfault 1\n' > vm0
mount --bind vm0 /proc/vmstat
printf 'MemTotal:       16000000 kB\nMemFree:         8000000 kB\nBuffers:           50000 kB\nCached:          3000000 kB\nSwapCached:            0 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nSReclaimable:     200000 kB\n' > mi0
mount --bind mi0 /proc/meminfo
}
fakevm2() {
printf 'cpu  200 20 100 1100 50 6 8 5 10 8\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 9000 1 2 3\nctxt 223456\nprocs_running 1\nprocs_blocked 0\n' > st0
printf 'nr_free_pages 1\npswpin 100\npswpout 220\npgpgin 93000\npgpgout 4400000\n' > vm0
printf 'MemTotal:       16000000 kB\nMemFree:         7000000 kB\nBuffers:           60000 kB\nCached:          3100000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1400000 kB\nSReclaimable:     300000 kB\n' > mi0
}
nmroot() {
mkdir -p fp/net fp/sys/fs
printf 'Linux version 6.1.0 (x@y) #1 SMP\n' > fp/version
printf 'cpu  1000 100 500 8000 200 50 25 0 0 0\ncpu0 1000 100 500 8000 200 50 25 0 0 0\nintr 123456 10 20 30\nctxt 987654\nbtime 1\nprocesses 4321\nprocs_running 1\n' > fp/stat
printf '0.10 0.20 0.30 2/345 6789\n' > fp/loadavg
printf 'Inter-|   Receive                                                |  Transmit\n face |bytes    packets errs drop fifo frame compressed multicast|bytes    packets errs drop fifo colls carrier compressed\n    lo: 1000000      100    0    0    0     0          0         0  1000000      100    0    0    0     0       0          0\n  eth0: 5000000    5000    0    0    0     0          0         0  2000000     2000    0    0    0     0       0          0\n' > fp/net/dev
printf 'MemTotal:       16000000 kB\nMemFree:         4000000 kB\nBuffers:          500000 kB\nCached:          2000000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nDirty:              1234 kB\nWriteback:            56 kB\nSlab:             300000 kB\n' > fp/meminfo
printf '   8       0 sda 100 0 2000 0 50 0 800 0 0 0 0\n   8       1 sda1 10 0 200 0 5 0 80 0 0 0 0\n   8       2 sda2 10 0 200 0 5 0 80 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n' > fp/diskstats
printf '3000\t0\t9000000\n' > fp/sys/fs/file-nr
}
# feedfifo FILE PREFIX N: FILE (in fp) becomes a FIFO that hands out PREFIX1.. PREFIXN, one per open
feedfifo() {
rm -f "fp/$1"
mkfifo "fp/$1"
( for i in $(seq 1 $3); do cat "$2$i" > "fp/$1"; sleep 0.05; done; sleep 30 ) &
}
# fakepid PID PPID COMM STATE UTIME STIME RSS CPU ARGS...: fp/PID with stat, cmdline, smaps
fakepid() {
d=fp/$1; mkdir -p $d
printf '%s (%s) %s %s 1 1 0 -1 0 0 0 0 0 %s %s 0 0 20 0 1 0 100 1000000 %s 0 0 0 0 0 0 0 0 0 0 0 0 0 17 %s 0 0 0 0 0\n' "$1" "$3" "$4" "$2" "$5" "$6" "$7" "$8" > $d/stat
shift 8
if [ $# -gt 0 ]; then printf '%s\0' "$@" > $d/cmdline; else : > $d/cmdline; fi
}
# toproot: fp with /proc/stat (1 cpu + 2 cpus), meminfo, loadavg and a few processes
toproot() {
mkdir -p fp
printf 'cpu  1000 100 500 8000 200 50 25 0 0 0\ncpu0 600 60 300 4000 100 30 15 0 0 0\ncpu1 400 40 200 4000 100 20 10 0 0 0\nintr 1\n' > fp/stat
printf 'MemTotal:       16000000 kB\nMemFree:         4000000 kB\nMemShared:          1000 kB\nShmem:              2000 kB\nBuffers:          500000 kB\nCached:          2000000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nDirty:              1234 kB\nWriteback:            56 kB\nAnonPages:       3000000 kB\nMapped:           400000 kB\nSlab:             300000 kB\n' > fp/meminfo
printf '0.10 0.20 0.30 2/345 6789\n' > fp/loadavg
fakepid 1 0 init S 10 5 4000 0 /sbin/init splash
fakepid 20 1 bash S 100 50 30000 1 -bash
fakepid 300 20 sleeper R 5000 1000 123456 0 /usr/bin/sleeper 100 --flag
fakepid 4000 20 kthreadd S 0 0 0 0
fakepid 55555 300 worker D 20 20 9999999 0 /opt/app/worker one two
}
toproot
printf 'cpu 100 2 3 4\ncpu0 100 2 3 4\n' > fp/stat
mount --bind fp /proc
timeout 20 bb top -bn1 -d 0.1 2>&1 | sed -n 2p
EOS
## top missing loadavg
export -f bb
unshare -rpfm --mount-proc bash <<'EOS'
fakeproc() {
printf 'cpu  100 5 50 1000 20 3 4 0 0 0\ncpu0 100 5 50 1000 20 3 4 0 0 0\nintr 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '   8       0 sda 12345 6789 1234567 8901 2345 6789 123456 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
mount --bind ds0 /proc/diskstats
}
fakeproc2() {
printf 'cpu  150 5 80 1100 25 3 6 0 0 0\ncpu0 150 5 80 1100 25 3 6 0 0 0\nintr 1\n' > st0
printf '5001.25 4001.00\n' > up0
printf '   8       0 sda 12445 6789 1235567 8901 2445 6789 123956 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
}
fakemp() {
printf 'cpu  300 10 150 3000 60 9 12 0 5 0\ncpu0 100 5 50 1000 20 3 4 0 2 0\ncpu1 200 5 100 2000 40 6 8 0 3 0\nintr 5000 1 2 3\nctxt 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        100        200   IO-APIC   1-edge      i8042\nNMI:          3          4   Non-maskable interrupts\n LOC:       1000       2000   Local timer interrupts\n' > intr0
mount --bind intr0 /proc/interrupts
printf '                    CPU0       CPU1\n          HI:          1          2\n       TIMER:        100        200\n      NET_RX:         10         20\n       SCHED:       5000       6000\n' > soft0
mount --bind soft0 /proc/softirqs
}
fakemp2() {
printf 'cpu  400 10 250 3200 70 12 18 0 5 0\ncpu0 150 5 90 1100 25 4 6 0 2 0\ncpu1 250 5 160 2100 45 8 12 0 3 0\nintr 5600 1 2 3\n' > st0
printf '5001.25 4001.00\n' > up0
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        150        260   IO-APIC   1-edge      i8042\nNMI:          5          6   Non-maskable interrupts\n LOC:       1500       2600   Local timer interrupts\n' > intr0
printf '                    CPU0       CPU1\n          HI:          2          3\n       TIMER:        150        260\n      NET_RX:         15         25\n       SCHED:       5300       6400\n' > soft0
}
fakemp3() {
printf 'cpu  500 10 300 3300 80 15 20 0 5 0\ncpu0 200 5 120 1150 30 5 7 0 2 0\ncpu1 300 5 180 2150 50 10 13 0 3 0\nintr 6000 1 2 3\n' > st0
printf '5002.25 4002.00\n' > up0
}
fakevm() {
printf 'cpu  100 10 50 1000 20 3 4 5 6 7\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 5000 1 2 3\nctxt 123456\nbtime 1\nprocesses 99\nprocs_running 3\nprocs_blocked 2\n' > st0
mount --bind st0 /proc/stat
printf 'nr_free_pages 1\npswpin 10\npswpout 20\npgpgin 3000\npgpgout 4000\npgfault 1\n' > vm0
mount --bind vm0 /proc/vmstat
printf 'MemTotal:       16000000 kB\nMemFree:         8000000 kB\nBuffers:           50000 kB\nCached:          3000000 kB\nSwapCached:            0 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nSReclaimable:     200000 kB\n' > mi0
mount --bind mi0 /proc/meminfo
}
fakevm2() {
printf 'cpu  200 20 100 1100 50 6 8 5 10 8\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 9000 1 2 3\nctxt 223456\nprocs_running 1\nprocs_blocked 0\n' > st0
printf 'nr_free_pages 1\npswpin 100\npswpout 220\npgpgin 93000\npgpgout 4400000\n' > vm0
printf 'MemTotal:       16000000 kB\nMemFree:         7000000 kB\nBuffers:           60000 kB\nCached:          3100000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1400000 kB\nSReclaimable:     300000 kB\n' > mi0
}
nmroot() {
mkdir -p fp/net fp/sys/fs
printf 'Linux version 6.1.0 (x@y) #1 SMP\n' > fp/version
printf 'cpu  1000 100 500 8000 200 50 25 0 0 0\ncpu0 1000 100 500 8000 200 50 25 0 0 0\nintr 123456 10 20 30\nctxt 987654\nbtime 1\nprocesses 4321\nprocs_running 1\n' > fp/stat
printf '0.10 0.20 0.30 2/345 6789\n' > fp/loadavg
printf 'Inter-|   Receive                                                |  Transmit\n face |bytes    packets errs drop fifo frame compressed multicast|bytes    packets errs drop fifo colls carrier compressed\n    lo: 1000000      100    0    0    0     0          0         0  1000000      100    0    0    0     0       0          0\n  eth0: 5000000    5000    0    0    0     0          0         0  2000000     2000    0    0    0     0       0          0\n' > fp/net/dev
printf 'MemTotal:       16000000 kB\nMemFree:         4000000 kB\nBuffers:          500000 kB\nCached:          2000000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nDirty:              1234 kB\nWriteback:            56 kB\nSlab:             300000 kB\n' > fp/meminfo
printf '   8       0 sda 100 0 2000 0 50 0 800 0 0 0 0\n   8       1 sda1 10 0 200 0 5 0 80 0 0 0 0\n   8       2 sda2 10 0 200 0 5 0 80 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n' > fp/diskstats
printf '3000\t0\t9000000\n' > fp/sys/fs/file-nr
}
# feedfifo FILE PREFIX N: FILE (in fp) becomes a FIFO that hands out PREFIX1.. PREFIXN, one per open
feedfifo() {
rm -f "fp/$1"
mkfifo "fp/$1"
( for i in $(seq 1 $3); do cat "$2$i" > "fp/$1"; sleep 0.05; done; sleep 30 ) &
}
# fakepid PID PPID COMM STATE UTIME STIME RSS CPU ARGS...: fp/PID with stat, cmdline, smaps
fakepid() {
d=fp/$1; mkdir -p $d
printf '%s (%s) %s %s 1 1 0 -1 0 0 0 0 0 %s %s 0 0 20 0 1 0 100 1000000 %s 0 0 0 0 0 0 0 0 0 0 0 0 0 17 %s 0 0 0 0 0\n' "$1" "$3" "$4" "$2" "$5" "$6" "$7" "$8" > $d/stat
shift 8
if [ $# -gt 0 ]; then printf '%s\0' "$@" > $d/cmdline; else : > $d/cmdline; fi
}
# toproot: fp with /proc/stat (1 cpu + 2 cpus), meminfo, loadavg and a few processes
toproot() {
mkdir -p fp
printf 'cpu  1000 100 500 8000 200 50 25 0 0 0\ncpu0 600 60 300 4000 100 30 15 0 0 0\ncpu1 400 40 200 4000 100 20 10 0 0 0\nintr 1\n' > fp/stat
printf 'MemTotal:       16000000 kB\nMemFree:         4000000 kB\nMemShared:          1000 kB\nShmem:              2000 kB\nBuffers:          500000 kB\nCached:          2000000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nDirty:              1234 kB\nWriteback:            56 kB\nAnonPages:       3000000 kB\nMapped:           400000 kB\nSlab:             300000 kB\n' > fp/meminfo
printf '0.10 0.20 0.30 2/345 6789\n' > fp/loadavg
fakepid 1 0 init S 10 5 4000 0 /sbin/init splash
fakepid 20 1 bash S 100 50 30000 1 -bash
fakepid 300 20 sleeper R 5000 1000 123456 0 /usr/bin/sleeper 100 --flag
fakepid 4000 20 kthreadd S 0 0 0 0
fakepid 55555 300 worker D 20 20 9999999 0 /opt/app/worker one two
}
toproot
rm fp/loadavg
mount --bind fp /proc
timeout 20 bb top -bn1 -d 0.1 2>&1 | sed -n 3p
EOS
## top missing meminfo
export -f bb
unshare -rpfm --mount-proc bash <<'EOS'
fakeproc() {
printf 'cpu  100 5 50 1000 20 3 4 0 0 0\ncpu0 100 5 50 1000 20 3 4 0 0 0\nintr 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '   8       0 sda 12345 6789 1234567 8901 2345 6789 123456 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
mount --bind ds0 /proc/diskstats
}
fakeproc2() {
printf 'cpu  150 5 80 1100 25 3 6 0 0 0\ncpu0 150 5 80 1100 25 3 6 0 0 0\nintr 1\n' > st0
printf '5001.25 4001.00\n' > up0
printf '   8       0 sda 12445 6789 1235567 8901 2445 6789 123956 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
}
fakemp() {
printf 'cpu  300 10 150 3000 60 9 12 0 5 0\ncpu0 100 5 50 1000 20 3 4 0 2 0\ncpu1 200 5 100 2000 40 6 8 0 3 0\nintr 5000 1 2 3\nctxt 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        100        200   IO-APIC   1-edge      i8042\nNMI:          3          4   Non-maskable interrupts\n LOC:       1000       2000   Local timer interrupts\n' > intr0
mount --bind intr0 /proc/interrupts
printf '                    CPU0       CPU1\n          HI:          1          2\n       TIMER:        100        200\n      NET_RX:         10         20\n       SCHED:       5000       6000\n' > soft0
mount --bind soft0 /proc/softirqs
}
fakemp2() {
printf 'cpu  400 10 250 3200 70 12 18 0 5 0\ncpu0 150 5 90 1100 25 4 6 0 2 0\ncpu1 250 5 160 2100 45 8 12 0 3 0\nintr 5600 1 2 3\n' > st0
printf '5001.25 4001.00\n' > up0
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        150        260   IO-APIC   1-edge      i8042\nNMI:          5          6   Non-maskable interrupts\n LOC:       1500       2600   Local timer interrupts\n' > intr0
printf '                    CPU0       CPU1\n          HI:          2          3\n       TIMER:        150        260\n      NET_RX:         15         25\n       SCHED:       5300       6400\n' > soft0
}
fakemp3() {
printf 'cpu  500 10 300 3300 80 15 20 0 5 0\ncpu0 200 5 120 1150 30 5 7 0 2 0\ncpu1 300 5 180 2150 50 10 13 0 3 0\nintr 6000 1 2 3\n' > st0
printf '5002.25 4002.00\n' > up0
}
fakevm() {
printf 'cpu  100 10 50 1000 20 3 4 5 6 7\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 5000 1 2 3\nctxt 123456\nbtime 1\nprocesses 99\nprocs_running 3\nprocs_blocked 2\n' > st0
mount --bind st0 /proc/stat
printf 'nr_free_pages 1\npswpin 10\npswpout 20\npgpgin 3000\npgpgout 4000\npgfault 1\n' > vm0
mount --bind vm0 /proc/vmstat
printf 'MemTotal:       16000000 kB\nMemFree:         8000000 kB\nBuffers:           50000 kB\nCached:          3000000 kB\nSwapCached:            0 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nSReclaimable:     200000 kB\n' > mi0
mount --bind mi0 /proc/meminfo
}
fakevm2() {
printf 'cpu  200 20 100 1100 50 6 8 5 10 8\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 9000 1 2 3\nctxt 223456\nprocs_running 1\nprocs_blocked 0\n' > st0
printf 'nr_free_pages 1\npswpin 100\npswpout 220\npgpgin 93000\npgpgout 4400000\n' > vm0
printf 'MemTotal:       16000000 kB\nMemFree:         7000000 kB\nBuffers:           60000 kB\nCached:          3100000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1400000 kB\nSReclaimable:     300000 kB\n' > mi0
}
nmroot() {
mkdir -p fp/net fp/sys/fs
printf 'Linux version 6.1.0 (x@y) #1 SMP\n' > fp/version
printf 'cpu  1000 100 500 8000 200 50 25 0 0 0\ncpu0 1000 100 500 8000 200 50 25 0 0 0\nintr 123456 10 20 30\nctxt 987654\nbtime 1\nprocesses 4321\nprocs_running 1\n' > fp/stat
printf '0.10 0.20 0.30 2/345 6789\n' > fp/loadavg
printf 'Inter-|   Receive                                                |  Transmit\n face |bytes    packets errs drop fifo frame compressed multicast|bytes    packets errs drop fifo colls carrier compressed\n    lo: 1000000      100    0    0    0     0          0         0  1000000      100    0    0    0     0       0          0\n  eth0: 5000000    5000    0    0    0     0          0         0  2000000     2000    0    0    0     0       0          0\n' > fp/net/dev
printf 'MemTotal:       16000000 kB\nMemFree:         4000000 kB\nBuffers:          500000 kB\nCached:          2000000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nDirty:              1234 kB\nWriteback:            56 kB\nSlab:             300000 kB\n' > fp/meminfo
printf '   8       0 sda 100 0 2000 0 50 0 800 0 0 0 0\n   8       1 sda1 10 0 200 0 5 0 80 0 0 0 0\n   8       2 sda2 10 0 200 0 5 0 80 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n' > fp/diskstats
printf '3000\t0\t9000000\n' > fp/sys/fs/file-nr
}
# feedfifo FILE PREFIX N: FILE (in fp) becomes a FIFO that hands out PREFIX1.. PREFIXN, one per open
feedfifo() {
rm -f "fp/$1"
mkfifo "fp/$1"
( for i in $(seq 1 $3); do cat "$2$i" > "fp/$1"; sleep 0.05; done; sleep 30 ) &
}
# fakepid PID PPID COMM STATE UTIME STIME RSS CPU ARGS...: fp/PID with stat, cmdline, smaps
fakepid() {
d=fp/$1; mkdir -p $d
printf '%s (%s) %s %s 1 1 0 -1 0 0 0 0 0 %s %s 0 0 20 0 1 0 100 1000000 %s 0 0 0 0 0 0 0 0 0 0 0 0 0 17 %s 0 0 0 0 0\n' "$1" "$3" "$4" "$2" "$5" "$6" "$7" "$8" > $d/stat
shift 8
if [ $# -gt 0 ]; then printf '%s\0' "$@" > $d/cmdline; else : > $d/cmdline; fi
}
# toproot: fp with /proc/stat (1 cpu + 2 cpus), meminfo, loadavg and a few processes
toproot() {
mkdir -p fp
printf 'cpu  1000 100 500 8000 200 50 25 0 0 0\ncpu0 600 60 300 4000 100 30 15 0 0 0\ncpu1 400 40 200 4000 100 20 10 0 0 0\nintr 1\n' > fp/stat
printf 'MemTotal:       16000000 kB\nMemFree:         4000000 kB\nMemShared:          1000 kB\nShmem:              2000 kB\nBuffers:          500000 kB\nCached:          2000000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nDirty:              1234 kB\nWriteback:            56 kB\nAnonPages:       3000000 kB\nMapped:           400000 kB\nSlab:             300000 kB\n' > fp/meminfo
printf '0.10 0.20 0.30 2/345 6789\n' > fp/loadavg
fakepid 1 0 init S 10 5 4000 0 /sbin/init splash
fakepid 20 1 bash S 100 50 30000 1 -bash
fakepid 300 20 sleeper R 5000 1000 123456 0 /usr/bin/sleeper 100 --flag
fakepid 4000 20 kthreadd S 0 0 0 0
fakepid 55555 300 worker D 20 20 9999999 0 /opt/app/worker one two
}
toproot
rm fp/meminfo
mount --bind fp /proc
timeout 20 bb top -bn1 -d 0.1 2>&1 | head -3; echo "rc=$?"
EOS
## top zero MemTotal divides by zero
export -f bb
unshare -rpfm --mount-proc bash <<'EOS'
fakeproc() {
printf 'cpu  100 5 50 1000 20 3 4 0 0 0\ncpu0 100 5 50 1000 20 3 4 0 0 0\nintr 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '   8       0 sda 12345 6789 1234567 8901 2345 6789 123456 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
mount --bind ds0 /proc/diskstats
}
fakeproc2() {
printf 'cpu  150 5 80 1100 25 3 6 0 0 0\ncpu0 150 5 80 1100 25 3 6 0 0 0\nintr 1\n' > st0
printf '5001.25 4001.00\n' > up0
printf '   8       0 sda 12445 6789 1235567 8901 2445 6789 123956 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
}
fakemp() {
printf 'cpu  300 10 150 3000 60 9 12 0 5 0\ncpu0 100 5 50 1000 20 3 4 0 2 0\ncpu1 200 5 100 2000 40 6 8 0 3 0\nintr 5000 1 2 3\nctxt 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        100        200   IO-APIC   1-edge      i8042\nNMI:          3          4   Non-maskable interrupts\n LOC:       1000       2000   Local timer interrupts\n' > intr0
mount --bind intr0 /proc/interrupts
printf '                    CPU0       CPU1\n          HI:          1          2\n       TIMER:        100        200\n      NET_RX:         10         20\n       SCHED:       5000       6000\n' > soft0
mount --bind soft0 /proc/softirqs
}
fakemp2() {
printf 'cpu  400 10 250 3200 70 12 18 0 5 0\ncpu0 150 5 90 1100 25 4 6 0 2 0\ncpu1 250 5 160 2100 45 8 12 0 3 0\nintr 5600 1 2 3\n' > st0
printf '5001.25 4001.00\n' > up0
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        150        260   IO-APIC   1-edge      i8042\nNMI:          5          6   Non-maskable interrupts\n LOC:       1500       2600   Local timer interrupts\n' > intr0
printf '                    CPU0       CPU1\n          HI:          2          3\n       TIMER:        150        260\n      NET_RX:         15         25\n       SCHED:       5300       6400\n' > soft0
}
fakemp3() {
printf 'cpu  500 10 300 3300 80 15 20 0 5 0\ncpu0 200 5 120 1150 30 5 7 0 2 0\ncpu1 300 5 180 2150 50 10 13 0 3 0\nintr 6000 1 2 3\n' > st0
printf '5002.25 4002.00\n' > up0
}
fakevm() {
printf 'cpu  100 10 50 1000 20 3 4 5 6 7\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 5000 1 2 3\nctxt 123456\nbtime 1\nprocesses 99\nprocs_running 3\nprocs_blocked 2\n' > st0
mount --bind st0 /proc/stat
printf 'nr_free_pages 1\npswpin 10\npswpout 20\npgpgin 3000\npgpgout 4000\npgfault 1\n' > vm0
mount --bind vm0 /proc/vmstat
printf 'MemTotal:       16000000 kB\nMemFree:         8000000 kB\nBuffers:           50000 kB\nCached:          3000000 kB\nSwapCached:            0 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nSReclaimable:     200000 kB\n' > mi0
mount --bind mi0 /proc/meminfo
}
fakevm2() {
printf 'cpu  200 20 100 1100 50 6 8 5 10 8\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 9000 1 2 3\nctxt 223456\nprocs_running 1\nprocs_blocked 0\n' > st0
printf 'nr_free_pages 1\npswpin 100\npswpout 220\npgpgin 93000\npgpgout 4400000\n' > vm0
printf 'MemTotal:       16000000 kB\nMemFree:         7000000 kB\nBuffers:           60000 kB\nCached:          3100000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1400000 kB\nSReclaimable:     300000 kB\n' > mi0
}
nmroot() {
mkdir -p fp/net fp/sys/fs
printf 'Linux version 6.1.0 (x@y) #1 SMP\n' > fp/version
printf 'cpu  1000 100 500 8000 200 50 25 0 0 0\ncpu0 1000 100 500 8000 200 50 25 0 0 0\nintr 123456 10 20 30\nctxt 987654\nbtime 1\nprocesses 4321\nprocs_running 1\n' > fp/stat
printf '0.10 0.20 0.30 2/345 6789\n' > fp/loadavg
printf 'Inter-|   Receive                                                |  Transmit\n face |bytes    packets errs drop fifo frame compressed multicast|bytes    packets errs drop fifo colls carrier compressed\n    lo: 1000000      100    0    0    0     0          0         0  1000000      100    0    0    0     0       0          0\n  eth0: 5000000    5000    0    0    0     0          0         0  2000000     2000    0    0    0     0       0          0\n' > fp/net/dev
printf 'MemTotal:       16000000 kB\nMemFree:         4000000 kB\nBuffers:          500000 kB\nCached:          2000000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nDirty:              1234 kB\nWriteback:            56 kB\nSlab:             300000 kB\n' > fp/meminfo
printf '   8       0 sda 100 0 2000 0 50 0 800 0 0 0 0\n   8       1 sda1 10 0 200 0 5 0 80 0 0 0 0\n   8       2 sda2 10 0 200 0 5 0 80 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n' > fp/diskstats
printf '3000\t0\t9000000\n' > fp/sys/fs/file-nr
}
# feedfifo FILE PREFIX N: FILE (in fp) becomes a FIFO that hands out PREFIX1.. PREFIXN, one per open
feedfifo() {
rm -f "fp/$1"
mkfifo "fp/$1"
( for i in $(seq 1 $3); do cat "$2$i" > "fp/$1"; sleep 0.05; done; sleep 30 ) &
}
# fakepid PID PPID COMM STATE UTIME STIME RSS CPU ARGS...: fp/PID with stat, cmdline, smaps
fakepid() {
d=fp/$1; mkdir -p $d
printf '%s (%s) %s %s 1 1 0 -1 0 0 0 0 0 %s %s 0 0 20 0 1 0 100 1000000 %s 0 0 0 0 0 0 0 0 0 0 0 0 0 17 %s 0 0 0 0 0\n' "$1" "$3" "$4" "$2" "$5" "$6" "$7" "$8" > $d/stat
shift 8
if [ $# -gt 0 ]; then printf '%s\0' "$@" > $d/cmdline; else : > $d/cmdline; fi
}
# toproot: fp with /proc/stat (1 cpu + 2 cpus), meminfo, loadavg and a few processes
toproot() {
mkdir -p fp
printf 'cpu  1000 100 500 8000 200 50 25 0 0 0\ncpu0 600 60 300 4000 100 30 15 0 0 0\ncpu1 400 40 200 4000 100 20 10 0 0 0\nintr 1\n' > fp/stat
printf 'MemTotal:       16000000 kB\nMemFree:         4000000 kB\nMemShared:          1000 kB\nShmem:              2000 kB\nBuffers:          500000 kB\nCached:          2000000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nDirty:              1234 kB\nWriteback:            56 kB\nAnonPages:       3000000 kB\nMapped:           400000 kB\nSlab:             300000 kB\n' > fp/meminfo
printf '0.10 0.20 0.30 2/345 6789\n' > fp/loadavg
fakepid 1 0 init S 10 5 4000 0 /sbin/init splash
fakepid 20 1 bash S 100 50 30000 1 -bash
fakepid 300 20 sleeper R 5000 1000 123456 0 /usr/bin/sleeper 100 --flag
fakepid 4000 20 kthreadd S 0 0 0 0
fakepid 55555 300 worker D 20 20 9999999 0 /opt/app/worker one two
}
toproot
printf 'MemTotal: 0 kB\n' > fp/meminfo
mount --bind fp /proc
timeout 20 bb top -bn1 -d 0.1 > /dev/null 2>&1; echo "rc=$?"
EOS
## top zombie and sleeping states
export -f bb
unshare -rpfm --mount-proc bash <<'EOS'
fakeproc() {
printf 'cpu  100 5 50 1000 20 3 4 0 0 0\ncpu0 100 5 50 1000 20 3 4 0 0 0\nintr 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '   8       0 sda 12345 6789 1234567 8901 2345 6789 123456 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
mount --bind ds0 /proc/diskstats
}
fakeproc2() {
printf 'cpu  150 5 80 1100 25 3 6 0 0 0\ncpu0 150 5 80 1100 25 3 6 0 0 0\nintr 1\n' > st0
printf '5001.25 4001.00\n' > up0
printf '   8       0 sda 12445 6789 1235567 8901 2445 6789 123956 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
}
fakemp() {
printf 'cpu  300 10 150 3000 60 9 12 0 5 0\ncpu0 100 5 50 1000 20 3 4 0 2 0\ncpu1 200 5 100 2000 40 6 8 0 3 0\nintr 5000 1 2 3\nctxt 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        100        200   IO-APIC   1-edge      i8042\nNMI:          3          4   Non-maskable interrupts\n LOC:       1000       2000   Local timer interrupts\n' > intr0
mount --bind intr0 /proc/interrupts
printf '                    CPU0       CPU1\n          HI:          1          2\n       TIMER:        100        200\n      NET_RX:         10         20\n       SCHED:       5000       6000\n' > soft0
mount --bind soft0 /proc/softirqs
}
fakemp2() {
printf 'cpu  400 10 250 3200 70 12 18 0 5 0\ncpu0 150 5 90 1100 25 4 6 0 2 0\ncpu1 250 5 160 2100 45 8 12 0 3 0\nintr 5600 1 2 3\n' > st0
printf '5001.25 4001.00\n' > up0
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        150        260   IO-APIC   1-edge      i8042\nNMI:          5          6   Non-maskable interrupts\n LOC:       1500       2600   Local timer interrupts\n' > intr0
printf '                    CPU0       CPU1\n          HI:          2          3\n       TIMER:        150        260\n      NET_RX:         15         25\n       SCHED:       5300       6400\n' > soft0
}
fakemp3() {
printf 'cpu  500 10 300 3300 80 15 20 0 5 0\ncpu0 200 5 120 1150 30 5 7 0 2 0\ncpu1 300 5 180 2150 50 10 13 0 3 0\nintr 6000 1 2 3\n' > st0
printf '5002.25 4002.00\n' > up0
}
fakevm() {
printf 'cpu  100 10 50 1000 20 3 4 5 6 7\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 5000 1 2 3\nctxt 123456\nbtime 1\nprocesses 99\nprocs_running 3\nprocs_blocked 2\n' > st0
mount --bind st0 /proc/stat
printf 'nr_free_pages 1\npswpin 10\npswpout 20\npgpgin 3000\npgpgout 4000\npgfault 1\n' > vm0
mount --bind vm0 /proc/vmstat
printf 'MemTotal:       16000000 kB\nMemFree:         8000000 kB\nBuffers:           50000 kB\nCached:          3000000 kB\nSwapCached:            0 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nSReclaimable:     200000 kB\n' > mi0
mount --bind mi0 /proc/meminfo
}
fakevm2() {
printf 'cpu  200 20 100 1100 50 6 8 5 10 8\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 9000 1 2 3\nctxt 223456\nprocs_running 1\nprocs_blocked 0\n' > st0
printf 'nr_free_pages 1\npswpin 100\npswpout 220\npgpgin 93000\npgpgout 4400000\n' > vm0
printf 'MemTotal:       16000000 kB\nMemFree:         7000000 kB\nBuffers:           60000 kB\nCached:          3100000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1400000 kB\nSReclaimable:     300000 kB\n' > mi0
}
nmroot() {
mkdir -p fp/net fp/sys/fs
printf 'Linux version 6.1.0 (x@y) #1 SMP\n' > fp/version
printf 'cpu  1000 100 500 8000 200 50 25 0 0 0\ncpu0 1000 100 500 8000 200 50 25 0 0 0\nintr 123456 10 20 30\nctxt 987654\nbtime 1\nprocesses 4321\nprocs_running 1\n' > fp/stat
printf '0.10 0.20 0.30 2/345 6789\n' > fp/loadavg
printf 'Inter-|   Receive                                                |  Transmit\n face |bytes    packets errs drop fifo frame compressed multicast|bytes    packets errs drop fifo colls carrier compressed\n    lo: 1000000      100    0    0    0     0          0         0  1000000      100    0    0    0     0       0          0\n  eth0: 5000000    5000    0    0    0     0          0         0  2000000     2000    0    0    0     0       0          0\n' > fp/net/dev
printf 'MemTotal:       16000000 kB\nMemFree:         4000000 kB\nBuffers:          500000 kB\nCached:          2000000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nDirty:              1234 kB\nWriteback:            56 kB\nSlab:             300000 kB\n' > fp/meminfo
printf '   8       0 sda 100 0 2000 0 50 0 800 0 0 0 0\n   8       1 sda1 10 0 200 0 5 0 80 0 0 0 0\n   8       2 sda2 10 0 200 0 5 0 80 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n' > fp/diskstats
printf '3000\t0\t9000000\n' > fp/sys/fs/file-nr
}
# feedfifo FILE PREFIX N: FILE (in fp) becomes a FIFO that hands out PREFIX1.. PREFIXN, one per open
feedfifo() {
rm -f "fp/$1"
mkfifo "fp/$1"
( for i in $(seq 1 $3); do cat "$2$i" > "fp/$1"; sleep 0.05; done; sleep 30 ) &
}
# fakepid PID PPID COMM STATE UTIME STIME RSS CPU ARGS...: fp/PID with stat, cmdline, smaps
fakepid() {
d=fp/$1; mkdir -p $d
printf '%s (%s) %s %s 1 1 0 -1 0 0 0 0 0 %s %s 0 0 20 0 1 0 100 1000000 %s 0 0 0 0 0 0 0 0 0 0 0 0 0 17 %s 0 0 0 0 0\n' "$1" "$3" "$4" "$2" "$5" "$6" "$7" "$8" > $d/stat
shift 8
if [ $# -gt 0 ]; then printf '%s\0' "$@" > $d/cmdline; else : > $d/cmdline; fi
}
# toproot: fp with /proc/stat (1 cpu + 2 cpus), meminfo, loadavg and a few processes
toproot() {
mkdir -p fp
printf 'cpu  1000 100 500 8000 200 50 25 0 0 0\ncpu0 600 60 300 4000 100 30 15 0 0 0\ncpu1 400 40 200 4000 100 20 10 0 0 0\nintr 1\n' > fp/stat
printf 'MemTotal:       16000000 kB\nMemFree:         4000000 kB\nMemShared:          1000 kB\nShmem:              2000 kB\nBuffers:          500000 kB\nCached:          2000000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nDirty:              1234 kB\nWriteback:            56 kB\nAnonPages:       3000000 kB\nMapped:           400000 kB\nSlab:             300000 kB\n' > fp/meminfo
printf '0.10 0.20 0.30 2/345 6789\n' > fp/loadavg
fakepid 1 0 init S 10 5 4000 0 /sbin/init splash
fakepid 20 1 bash S 100 50 30000 1 -bash
fakepid 300 20 sleeper R 5000 1000 123456 0 /usr/bin/sleeper 100 --flag
fakepid 4000 20 kthreadd S 0 0 0 0
fakepid 55555 300 worker D 20 20 9999999 0 /opt/app/worker one two
}
toproot
fakepid 777 1 zed Z 1 1 0 2 
fakepid 778 1 stopped T 1 1 100 3 /bin/stopped
mount --bind fp /proc
timeout 20 bb top -bn1 -d 0.1 | sed -E 's/ +/ /g' | grep -E "zed|stopped"
EOS
## top cmdline with control characters
export -f bb
unshare -rpfm --mount-proc bash <<'EOS'
fakeproc() {
printf 'cpu  100 5 50 1000 20 3 4 0 0 0\ncpu0 100 5 50 1000 20 3 4 0 0 0\nintr 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '   8       0 sda 12345 6789 1234567 8901 2345 6789 123456 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
mount --bind ds0 /proc/diskstats
}
fakeproc2() {
printf 'cpu  150 5 80 1100 25 3 6 0 0 0\ncpu0 150 5 80 1100 25 3 6 0 0 0\nintr 1\n' > st0
printf '5001.25 4001.00\n' > up0
printf '   8       0 sda 12445 6789 1235567 8901 2445 6789 123956 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
}
fakemp() {
printf 'cpu  300 10 150 3000 60 9 12 0 5 0\ncpu0 100 5 50 1000 20 3 4 0 2 0\ncpu1 200 5 100 2000 40 6 8 0 3 0\nintr 5000 1 2 3\nctxt 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        100        200   IO-APIC   1-edge      i8042\nNMI:          3          4   Non-maskable interrupts\n LOC:       1000       2000   Local timer interrupts\n' > intr0
mount --bind intr0 /proc/interrupts
printf '                    CPU0       CPU1\n          HI:          1          2\n       TIMER:        100        200\n      NET_RX:         10         20\n       SCHED:       5000       6000\n' > soft0
mount --bind soft0 /proc/softirqs
}
fakemp2() {
printf 'cpu  400 10 250 3200 70 12 18 0 5 0\ncpu0 150 5 90 1100 25 4 6 0 2 0\ncpu1 250 5 160 2100 45 8 12 0 3 0\nintr 5600 1 2 3\n' > st0
printf '5001.25 4001.00\n' > up0
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        150        260   IO-APIC   1-edge      i8042\nNMI:          5          6   Non-maskable interrupts\n LOC:       1500       2600   Local timer interrupts\n' > intr0
printf '                    CPU0       CPU1\n          HI:          2          3\n       TIMER:        150        260\n      NET_RX:         15         25\n       SCHED:       5300       6400\n' > soft0
}
fakemp3() {
printf 'cpu  500 10 300 3300 80 15 20 0 5 0\ncpu0 200 5 120 1150 30 5 7 0 2 0\ncpu1 300 5 180 2150 50 10 13 0 3 0\nintr 6000 1 2 3\n' > st0
printf '5002.25 4002.00\n' > up0
}
fakevm() {
printf 'cpu  100 10 50 1000 20 3 4 5 6 7\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 5000 1 2 3\nctxt 123456\nbtime 1\nprocesses 99\nprocs_running 3\nprocs_blocked 2\n' > st0
mount --bind st0 /proc/stat
printf 'nr_free_pages 1\npswpin 10\npswpout 20\npgpgin 3000\npgpgout 4000\npgfault 1\n' > vm0
mount --bind vm0 /proc/vmstat
printf 'MemTotal:       16000000 kB\nMemFree:         8000000 kB\nBuffers:           50000 kB\nCached:          3000000 kB\nSwapCached:            0 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nSReclaimable:     200000 kB\n' > mi0
mount --bind mi0 /proc/meminfo
}
fakevm2() {
printf 'cpu  200 20 100 1100 50 6 8 5 10 8\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 9000 1 2 3\nctxt 223456\nprocs_running 1\nprocs_blocked 0\n' > st0
printf 'nr_free_pages 1\npswpin 100\npswpout 220\npgpgin 93000\npgpgout 4400000\n' > vm0
printf 'MemTotal:       16000000 kB\nMemFree:         7000000 kB\nBuffers:           60000 kB\nCached:          3100000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1400000 kB\nSReclaimable:     300000 kB\n' > mi0
}
nmroot() {
mkdir -p fp/net fp/sys/fs
printf 'Linux version 6.1.0 (x@y) #1 SMP\n' > fp/version
printf 'cpu  1000 100 500 8000 200 50 25 0 0 0\ncpu0 1000 100 500 8000 200 50 25 0 0 0\nintr 123456 10 20 30\nctxt 987654\nbtime 1\nprocesses 4321\nprocs_running 1\n' > fp/stat
printf '0.10 0.20 0.30 2/345 6789\n' > fp/loadavg
printf 'Inter-|   Receive                                                |  Transmit\n face |bytes    packets errs drop fifo frame compressed multicast|bytes    packets errs drop fifo colls carrier compressed\n    lo: 1000000      100    0    0    0     0          0         0  1000000      100    0    0    0     0       0          0\n  eth0: 5000000    5000    0    0    0     0          0         0  2000000     2000    0    0    0     0       0          0\n' > fp/net/dev
printf 'MemTotal:       16000000 kB\nMemFree:         4000000 kB\nBuffers:          500000 kB\nCached:          2000000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nDirty:              1234 kB\nWriteback:            56 kB\nSlab:             300000 kB\n' > fp/meminfo
printf '   8       0 sda 100 0 2000 0 50 0 800 0 0 0 0\n   8       1 sda1 10 0 200 0 5 0 80 0 0 0 0\n   8       2 sda2 10 0 200 0 5 0 80 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n' > fp/diskstats
printf '3000\t0\t9000000\n' > fp/sys/fs/file-nr
}
# feedfifo FILE PREFIX N: FILE (in fp) becomes a FIFO that hands out PREFIX1.. PREFIXN, one per open
feedfifo() {
rm -f "fp/$1"
mkfifo "fp/$1"
( for i in $(seq 1 $3); do cat "$2$i" > "fp/$1"; sleep 0.05; done; sleep 30 ) &
}
# fakepid PID PPID COMM STATE UTIME STIME RSS CPU ARGS...: fp/PID with stat, cmdline, smaps
fakepid() {
d=fp/$1; mkdir -p $d
printf '%s (%s) %s %s 1 1 0 -1 0 0 0 0 0 %s %s 0 0 20 0 1 0 100 1000000 %s 0 0 0 0 0 0 0 0 0 0 0 0 0 17 %s 0 0 0 0 0\n' "$1" "$3" "$4" "$2" "$5" "$6" "$7" "$8" > $d/stat
shift 8
if [ $# -gt 0 ]; then printf '%s\0' "$@" > $d/cmdline; else : > $d/cmdline; fi
}
# toproot: fp with /proc/stat (1 cpu + 2 cpus), meminfo, loadavg and a few processes
toproot() {
mkdir -p fp
printf 'cpu  1000 100 500 8000 200 50 25 0 0 0\ncpu0 600 60 300 4000 100 30 15 0 0 0\ncpu1 400 40 200 4000 100 20 10 0 0 0\nintr 1\n' > fp/stat
printf 'MemTotal:       16000000 kB\nMemFree:         4000000 kB\nMemShared:          1000 kB\nShmem:              2000 kB\nBuffers:          500000 kB\nCached:          2000000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nDirty:              1234 kB\nWriteback:            56 kB\nAnonPages:       3000000 kB\nMapped:           400000 kB\nSlab:             300000 kB\n' > fp/meminfo
printf '0.10 0.20 0.30 2/345 6789\n' > fp/loadavg
fakepid 1 0 init S 10 5 4000 0 /sbin/init splash
fakepid 20 1 bash S 100 50 30000 1 -bash
fakepid 300 20 sleeper R 5000 1000 123456 0 /usr/bin/sleeper 100 --flag
fakepid 4000 20 kthreadd S 0 0 0 0
fakepid 55555 300 worker D 20 20 9999999 0 /opt/app/worker one two
}
toproot
fakepid 779 1 ctl S 1 1 100 3 "$(printf 'a\tb\033[2Jc')" x
mount --bind fp /proc
timeout 20 bb top -bn1 -d 0.1 | sed -E 's/ +/ /g' | grep ctl | od -c | head -3
EOS
## top thread name differs from argv0
export -f bb
unshare -rpfm --mount-proc bash <<'EOS'
fakeproc() {
printf 'cpu  100 5 50 1000 20 3 4 0 0 0\ncpu0 100 5 50 1000 20 3 4 0 0 0\nintr 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '   8       0 sda 12345 6789 1234567 8901 2345 6789 123456 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
mount --bind ds0 /proc/diskstats
}
fakeproc2() {
printf 'cpu  150 5 80 1100 25 3 6 0 0 0\ncpu0 150 5 80 1100 25 3 6 0 0 0\nintr 1\n' > st0
printf '5001.25 4001.00\n' > up0
printf '   8       0 sda 12445 6789 1235567 8901 2445 6789 123956 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
}
fakemp() {
printf 'cpu  300 10 150 3000 60 9 12 0 5 0\ncpu0 100 5 50 1000 20 3 4 0 2 0\ncpu1 200 5 100 2000 40 6 8 0 3 0\nintr 5000 1 2 3\nctxt 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        100        200   IO-APIC   1-edge      i8042\nNMI:          3          4   Non-maskable interrupts\n LOC:       1000       2000   Local timer interrupts\n' > intr0
mount --bind intr0 /proc/interrupts
printf '                    CPU0       CPU1\n          HI:          1          2\n       TIMER:        100        200\n      NET_RX:         10         20\n       SCHED:       5000       6000\n' > soft0
mount --bind soft0 /proc/softirqs
}
fakemp2() {
printf 'cpu  400 10 250 3200 70 12 18 0 5 0\ncpu0 150 5 90 1100 25 4 6 0 2 0\ncpu1 250 5 160 2100 45 8 12 0 3 0\nintr 5600 1 2 3\n' > st0
printf '5001.25 4001.00\n' > up0
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        150        260   IO-APIC   1-edge      i8042\nNMI:          5          6   Non-maskable interrupts\n LOC:       1500       2600   Local timer interrupts\n' > intr0
printf '                    CPU0       CPU1\n          HI:          2          3\n       TIMER:        150        260\n      NET_RX:         15         25\n       SCHED:       5300       6400\n' > soft0
}
fakemp3() {
printf 'cpu  500 10 300 3300 80 15 20 0 5 0\ncpu0 200 5 120 1150 30 5 7 0 2 0\ncpu1 300 5 180 2150 50 10 13 0 3 0\nintr 6000 1 2 3\n' > st0
printf '5002.25 4002.00\n' > up0
}
fakevm() {
printf 'cpu  100 10 50 1000 20 3 4 5 6 7\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 5000 1 2 3\nctxt 123456\nbtime 1\nprocesses 99\nprocs_running 3\nprocs_blocked 2\n' > st0
mount --bind st0 /proc/stat
printf 'nr_free_pages 1\npswpin 10\npswpout 20\npgpgin 3000\npgpgout 4000\npgfault 1\n' > vm0
mount --bind vm0 /proc/vmstat
printf 'MemTotal:       16000000 kB\nMemFree:         8000000 kB\nBuffers:           50000 kB\nCached:          3000000 kB\nSwapCached:            0 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nSReclaimable:     200000 kB\n' > mi0
mount --bind mi0 /proc/meminfo
}
fakevm2() {
printf 'cpu  200 20 100 1100 50 6 8 5 10 8\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 9000 1 2 3\nctxt 223456\nprocs_running 1\nprocs_blocked 0\n' > st0
printf 'nr_free_pages 1\npswpin 100\npswpout 220\npgpgin 93000\npgpgout 4400000\n' > vm0
printf 'MemTotal:       16000000 kB\nMemFree:         7000000 kB\nBuffers:           60000 kB\nCached:          3100000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1400000 kB\nSReclaimable:     300000 kB\n' > mi0
}
nmroot() {
mkdir -p fp/net fp/sys/fs
printf 'Linux version 6.1.0 (x@y) #1 SMP\n' > fp/version
printf 'cpu  1000 100 500 8000 200 50 25 0 0 0\ncpu0 1000 100 500 8000 200 50 25 0 0 0\nintr 123456 10 20 30\nctxt 987654\nbtime 1\nprocesses 4321\nprocs_running 1\n' > fp/stat
printf '0.10 0.20 0.30 2/345 6789\n' > fp/loadavg
printf 'Inter-|   Receive                                                |  Transmit\n face |bytes    packets errs drop fifo frame compressed multicast|bytes    packets errs drop fifo colls carrier compressed\n    lo: 1000000      100    0    0    0     0          0         0  1000000      100    0    0    0     0       0          0\n  eth0: 5000000    5000    0    0    0     0          0         0  2000000     2000    0    0    0     0       0          0\n' > fp/net/dev
printf 'MemTotal:       16000000 kB\nMemFree:         4000000 kB\nBuffers:          500000 kB\nCached:          2000000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nDirty:              1234 kB\nWriteback:            56 kB\nSlab:             300000 kB\n' > fp/meminfo
printf '   8       0 sda 100 0 2000 0 50 0 800 0 0 0 0\n   8       1 sda1 10 0 200 0 5 0 80 0 0 0 0\n   8       2 sda2 10 0 200 0 5 0 80 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n' > fp/diskstats
printf '3000\t0\t9000000\n' > fp/sys/fs/file-nr
}
# feedfifo FILE PREFIX N: FILE (in fp) becomes a FIFO that hands out PREFIX1.. PREFIXN, one per open
feedfifo() {
rm -f "fp/$1"
mkfifo "fp/$1"
( for i in $(seq 1 $3); do cat "$2$i" > "fp/$1"; sleep 0.05; done; sleep 30 ) &
}
# fakepid PID PPID COMM STATE UTIME STIME RSS CPU ARGS...: fp/PID with stat, cmdline, smaps
fakepid() {
d=fp/$1; mkdir -p $d
printf '%s (%s) %s %s 1 1 0 -1 0 0 0 0 0 %s %s 0 0 20 0 1 0 100 1000000 %s 0 0 0 0 0 0 0 0 0 0 0 0 0 17 %s 0 0 0 0 0\n' "$1" "$3" "$4" "$2" "$5" "$6" "$7" "$8" > $d/stat
shift 8
if [ $# -gt 0 ]; then printf '%s\0' "$@" > $d/cmdline; else : > $d/cmdline; fi
}
# toproot: fp with /proc/stat (1 cpu + 2 cpus), meminfo, loadavg and a few processes
toproot() {
mkdir -p fp
printf 'cpu  1000 100 500 8000 200 50 25 0 0 0\ncpu0 600 60 300 4000 100 30 15 0 0 0\ncpu1 400 40 200 4000 100 20 10 0 0 0\nintr 1\n' > fp/stat
printf 'MemTotal:       16000000 kB\nMemFree:         4000000 kB\nMemShared:          1000 kB\nShmem:              2000 kB\nBuffers:          500000 kB\nCached:          2000000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nDirty:              1234 kB\nWriteback:            56 kB\nAnonPages:       3000000 kB\nMapped:           400000 kB\nSlab:             300000 kB\n' > fp/meminfo
printf '0.10 0.20 0.30 2/345 6789\n' > fp/loadavg
fakepid 1 0 init S 10 5 4000 0 /sbin/init splash
fakepid 20 1 bash S 100 50 30000 1 -bash
fakepid 300 20 sleeper R 5000 1000 123456 0 /usr/bin/sleeper 100 --flag
fakepid 4000 20 kthreadd S 0 0 0 0
fakepid 55555 300 worker D 20 20 9999999 0 /opt/app/worker one two
}
toproot
fakepid 780 1 other S 1 1 100 3 /bin/prog arg
mount --bind fp /proc
timeout 20 bb top -bn1 -d 0.1 | sed -E 's/ +/ /g' | grep -E "prog|other"
EOS
## top long pids shrink the columns
export -f bb
unshare -rpfm --mount-proc bash <<'EOS'
fakeproc() {
printf 'cpu  100 5 50 1000 20 3 4 0 0 0\ncpu0 100 5 50 1000 20 3 4 0 0 0\nintr 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '   8       0 sda 12345 6789 1234567 8901 2345 6789 123456 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
mount --bind ds0 /proc/diskstats
}
fakeproc2() {
printf 'cpu  150 5 80 1100 25 3 6 0 0 0\ncpu0 150 5 80 1100 25 3 6 0 0 0\nintr 1\n' > st0
printf '5001.25 4001.00\n' > up0
printf '   8       0 sda 12445 6789 1235567 8901 2445 6789 123956 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
}
fakemp() {
printf 'cpu  300 10 150 3000 60 9 12 0 5 0\ncpu0 100 5 50 1000 20 3 4 0 2 0\ncpu1 200 5 100 2000 40 6 8 0 3 0\nintr 5000 1 2 3\nctxt 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        100        200   IO-APIC   1-edge      i8042\nNMI:          3          4   Non-maskable interrupts\n LOC:       1000       2000   Local timer interrupts\n' > intr0
mount --bind intr0 /proc/interrupts
printf '                    CPU0       CPU1\n          HI:          1          2\n       TIMER:        100        200\n      NET_RX:         10         20\n       SCHED:       5000       6000\n' > soft0
mount --bind soft0 /proc/softirqs
}
fakemp2() {
printf 'cpu  400 10 250 3200 70 12 18 0 5 0\ncpu0 150 5 90 1100 25 4 6 0 2 0\ncpu1 250 5 160 2100 45 8 12 0 3 0\nintr 5600 1 2 3\n' > st0
printf '5001.25 4001.00\n' > up0
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        150        260   IO-APIC   1-edge      i8042\nNMI:          5          6   Non-maskable interrupts\n LOC:       1500       2600   Local timer interrupts\n' > intr0
printf '                    CPU0       CPU1\n          HI:          2          3\n       TIMER:        150        260\n      NET_RX:         15         25\n       SCHED:       5300       6400\n' > soft0
}
fakemp3() {
printf 'cpu  500 10 300 3300 80 15 20 0 5 0\ncpu0 200 5 120 1150 30 5 7 0 2 0\ncpu1 300 5 180 2150 50 10 13 0 3 0\nintr 6000 1 2 3\n' > st0
printf '5002.25 4002.00\n' > up0
}
fakevm() {
printf 'cpu  100 10 50 1000 20 3 4 5 6 7\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 5000 1 2 3\nctxt 123456\nbtime 1\nprocesses 99\nprocs_running 3\nprocs_blocked 2\n' > st0
mount --bind st0 /proc/stat
printf 'nr_free_pages 1\npswpin 10\npswpout 20\npgpgin 3000\npgpgout 4000\npgfault 1\n' > vm0
mount --bind vm0 /proc/vmstat
printf 'MemTotal:       16000000 kB\nMemFree:         8000000 kB\nBuffers:           50000 kB\nCached:          3000000 kB\nSwapCached:            0 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nSReclaimable:     200000 kB\n' > mi0
mount --bind mi0 /proc/meminfo
}
fakevm2() {
printf 'cpu  200 20 100 1100 50 6 8 5 10 8\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 9000 1 2 3\nctxt 223456\nprocs_running 1\nprocs_blocked 0\n' > st0
printf 'nr_free_pages 1\npswpin 100\npswpout 220\npgpgin 93000\npgpgout 4400000\n' > vm0
printf 'MemTotal:       16000000 kB\nMemFree:         7000000 kB\nBuffers:           60000 kB\nCached:          3100000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1400000 kB\nSReclaimable:     300000 kB\n' > mi0
}
nmroot() {
mkdir -p fp/net fp/sys/fs
printf 'Linux version 6.1.0 (x@y) #1 SMP\n' > fp/version
printf 'cpu  1000 100 500 8000 200 50 25 0 0 0\ncpu0 1000 100 500 8000 200 50 25 0 0 0\nintr 123456 10 20 30\nctxt 987654\nbtime 1\nprocesses 4321\nprocs_running 1\n' > fp/stat
printf '0.10 0.20 0.30 2/345 6789\n' > fp/loadavg
printf 'Inter-|   Receive                                                |  Transmit\n face |bytes    packets errs drop fifo frame compressed multicast|bytes    packets errs drop fifo colls carrier compressed\n    lo: 1000000      100    0    0    0     0          0         0  1000000      100    0    0    0     0       0          0\n  eth0: 5000000    5000    0    0    0     0          0         0  2000000     2000    0    0    0     0       0          0\n' > fp/net/dev
printf 'MemTotal:       16000000 kB\nMemFree:         4000000 kB\nBuffers:          500000 kB\nCached:          2000000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nDirty:              1234 kB\nWriteback:            56 kB\nSlab:             300000 kB\n' > fp/meminfo
printf '   8       0 sda 100 0 2000 0 50 0 800 0 0 0 0\n   8       1 sda1 10 0 200 0 5 0 80 0 0 0 0\n   8       2 sda2 10 0 200 0 5 0 80 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n' > fp/diskstats
printf '3000\t0\t9000000\n' > fp/sys/fs/file-nr
}
# feedfifo FILE PREFIX N: FILE (in fp) becomes a FIFO that hands out PREFIX1.. PREFIXN, one per open
feedfifo() {
rm -f "fp/$1"
mkfifo "fp/$1"
( for i in $(seq 1 $3); do cat "$2$i" > "fp/$1"; sleep 0.05; done; sleep 30 ) &
}
# fakepid PID PPID COMM STATE UTIME STIME RSS CPU ARGS...: fp/PID with stat, cmdline, smaps
fakepid() {
d=fp/$1; mkdir -p $d
printf '%s (%s) %s %s 1 1 0 -1 0 0 0 0 0 %s %s 0 0 20 0 1 0 100 1000000 %s 0 0 0 0 0 0 0 0 0 0 0 0 0 17 %s 0 0 0 0 0\n' "$1" "$3" "$4" "$2" "$5" "$6" "$7" "$8" > $d/stat
shift 8
if [ $# -gt 0 ]; then printf '%s\0' "$@" > $d/cmdline; else : > $d/cmdline; fi
}
# toproot: fp with /proc/stat (1 cpu + 2 cpus), meminfo, loadavg and a few processes
toproot() {
mkdir -p fp
printf 'cpu  1000 100 500 8000 200 50 25 0 0 0\ncpu0 600 60 300 4000 100 30 15 0 0 0\ncpu1 400 40 200 4000 100 20 10 0 0 0\nintr 1\n' > fp/stat
printf 'MemTotal:       16000000 kB\nMemFree:         4000000 kB\nMemShared:          1000 kB\nShmem:              2000 kB\nBuffers:          500000 kB\nCached:          2000000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nDirty:              1234 kB\nWriteback:            56 kB\nAnonPages:       3000000 kB\nMapped:           400000 kB\nSlab:             300000 kB\n' > fp/meminfo
printf '0.10 0.20 0.30 2/345 6789\n' > fp/loadavg
fakepid 1 0 init S 10 5 4000 0 /sbin/init splash
fakepid 20 1 bash S 100 50 30000 1 -bash
fakepid 300 20 sleeper R 5000 1000 123456 0 /usr/bin/sleeper 100 --flag
fakepid 4000 20 kthreadd S 0 0 0 0
fakepid 55555 300 worker D 20 20 9999999 0 /opt/app/worker one two
}
toproot
fakepid 4194304 4194303 longpid S 1 1 100 3 /bin/long
fakepid 123456 1234567 midpid S 1 1 100 3 /bin/mid
mount --bind fp /proc
timeout 20 bb top -bn1 -d 0.1 | grep -E "long|mid" 
EOS
## top sorts by memory with the m key from stdin
export -f bb
unshare -rpfm --mount-proc bash <<'EOS'
fakeproc() {
printf 'cpu  100 5 50 1000 20 3 4 0 0 0\ncpu0 100 5 50 1000 20 3 4 0 0 0\nintr 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '   8       0 sda 12345 6789 1234567 8901 2345 6789 123456 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
mount --bind ds0 /proc/diskstats
}
fakeproc2() {
printf 'cpu  150 5 80 1100 25 3 6 0 0 0\ncpu0 150 5 80 1100 25 3 6 0 0 0\nintr 1\n' > st0
printf '5001.25 4001.00\n' > up0
printf '   8       0 sda 12445 6789 1235567 8901 2445 6789 123956 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
}
fakemp() {
printf 'cpu  300 10 150 3000 60 9 12 0 5 0\ncpu0 100 5 50 1000 20 3 4 0 2 0\ncpu1 200 5 100 2000 40 6 8 0 3 0\nintr 5000 1 2 3\nctxt 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        100        200   IO-APIC   1-edge      i8042\nNMI:          3          4   Non-maskable interrupts\n LOC:       1000       2000   Local timer interrupts\n' > intr0
mount --bind intr0 /proc/interrupts
printf '                    CPU0       CPU1\n          HI:          1          2\n       TIMER:        100        200\n      NET_RX:         10         20\n       SCHED:       5000       6000\n' > soft0
mount --bind soft0 /proc/softirqs
}
fakemp2() {
printf 'cpu  400 10 250 3200 70 12 18 0 5 0\ncpu0 150 5 90 1100 25 4 6 0 2 0\ncpu1 250 5 160 2100 45 8 12 0 3 0\nintr 5600 1 2 3\n' > st0
printf '5001.25 4001.00\n' > up0
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        150        260   IO-APIC   1-edge      i8042\nNMI:          5          6   Non-maskable interrupts\n LOC:       1500       2600   Local timer interrupts\n' > intr0
printf '                    CPU0       CPU1\n          HI:          2          3\n       TIMER:        150        260\n      NET_RX:         15         25\n       SCHED:       5300       6400\n' > soft0
}
fakemp3() {
printf 'cpu  500 10 300 3300 80 15 20 0 5 0\ncpu0 200 5 120 1150 30 5 7 0 2 0\ncpu1 300 5 180 2150 50 10 13 0 3 0\nintr 6000 1 2 3\n' > st0
printf '5002.25 4002.00\n' > up0
}
fakevm() {
printf 'cpu  100 10 50 1000 20 3 4 5 6 7\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 5000 1 2 3\nctxt 123456\nbtime 1\nprocesses 99\nprocs_running 3\nprocs_blocked 2\n' > st0
mount --bind st0 /proc/stat
printf 'nr_free_pages 1\npswpin 10\npswpout 20\npgpgin 3000\npgpgout 4000\npgfault 1\n' > vm0
mount --bind vm0 /proc/vmstat
printf 'MemTotal:       16000000 kB\nMemFree:         8000000 kB\nBuffers:           50000 kB\nCached:          3000000 kB\nSwapCached:            0 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nSReclaimable:     200000 kB\n' > mi0
mount --bind mi0 /proc/meminfo
}
fakevm2() {
printf 'cpu  200 20 100 1100 50 6 8 5 10 8\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 9000 1 2 3\nctxt 223456\nprocs_running 1\nprocs_blocked 0\n' > st0
printf 'nr_free_pages 1\npswpin 100\npswpout 220\npgpgin 93000\npgpgout 4400000\n' > vm0
printf 'MemTotal:       16000000 kB\nMemFree:         7000000 kB\nBuffers:           60000 kB\nCached:          3100000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1400000 kB\nSReclaimable:     300000 kB\n' > mi0
}
nmroot() {
mkdir -p fp/net fp/sys/fs
printf 'Linux version 6.1.0 (x@y) #1 SMP\n' > fp/version
printf 'cpu  1000 100 500 8000 200 50 25 0 0 0\ncpu0 1000 100 500 8000 200 50 25 0 0 0\nintr 123456 10 20 30\nctxt 987654\nbtime 1\nprocesses 4321\nprocs_running 1\n' > fp/stat
printf '0.10 0.20 0.30 2/345 6789\n' > fp/loadavg
printf 'Inter-|   Receive                                                |  Transmit\n face |bytes    packets errs drop fifo frame compressed multicast|bytes    packets errs drop fifo colls carrier compressed\n    lo: 1000000      100    0    0    0     0          0         0  1000000      100    0    0    0     0       0          0\n  eth0: 5000000    5000    0    0    0     0          0         0  2000000     2000    0    0    0     0       0          0\n' > fp/net/dev
printf 'MemTotal:       16000000 kB\nMemFree:         4000000 kB\nBuffers:          500000 kB\nCached:          2000000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nDirty:              1234 kB\nWriteback:            56 kB\nSlab:             300000 kB\n' > fp/meminfo
printf '   8       0 sda 100 0 2000 0 50 0 800 0 0 0 0\n   8       1 sda1 10 0 200 0 5 0 80 0 0 0 0\n   8       2 sda2 10 0 200 0 5 0 80 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n' > fp/diskstats
printf '3000\t0\t9000000\n' > fp/sys/fs/file-nr
}
# feedfifo FILE PREFIX N: FILE (in fp) becomes a FIFO that hands out PREFIX1.. PREFIXN, one per open
feedfifo() {
rm -f "fp/$1"
mkfifo "fp/$1"
( for i in $(seq 1 $3); do cat "$2$i" > "fp/$1"; sleep 0.05; done; sleep 30 ) &
}
# fakepid PID PPID COMM STATE UTIME STIME RSS CPU ARGS...: fp/PID with stat, cmdline, smaps
fakepid() {
d=fp/$1; mkdir -p $d
printf '%s (%s) %s %s 1 1 0 -1 0 0 0 0 0 %s %s 0 0 20 0 1 0 100 1000000 %s 0 0 0 0 0 0 0 0 0 0 0 0 0 17 %s 0 0 0 0 0\n' "$1" "$3" "$4" "$2" "$5" "$6" "$7" "$8" > $d/stat
shift 8
if [ $# -gt 0 ]; then printf '%s\0' "$@" > $d/cmdline; else : > $d/cmdline; fi
}
# toproot: fp with /proc/stat (1 cpu + 2 cpus), meminfo, loadavg and a few processes
toproot() {
mkdir -p fp
printf 'cpu  1000 100 500 8000 200 50 25 0 0 0\ncpu0 600 60 300 4000 100 30 15 0 0 0\ncpu1 400 40 200 4000 100 20 10 0 0 0\nintr 1\n' > fp/stat
printf 'MemTotal:       16000000 kB\nMemFree:         4000000 kB\nMemShared:          1000 kB\nShmem:              2000 kB\nBuffers:          500000 kB\nCached:          2000000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nDirty:              1234 kB\nWriteback:            56 kB\nAnonPages:       3000000 kB\nMapped:           400000 kB\nSlab:             300000 kB\n' > fp/meminfo
printf '0.10 0.20 0.30 2/345 6789\n' > fp/loadavg
fakepid 1 0 init S 10 5 4000 0 /sbin/init splash
fakepid 20 1 bash S 100 50 30000 1 -bash
fakepid 300 20 sleeper R 5000 1000 123456 0 /usr/bin/sleeper 100 --flag
fakepid 4000 20 kthreadd S 0 0 0 0
fakepid 55555 300 worker D 20 20 9999999 0 /opt/app/worker one two
}
toproot
mount --bind fp /proc
printf 'm' | timeout 20 bb top -bn1 -d 0.1 | sed -E 's/ +/ /g' | sed -n 5,9p
EOS
## top sorts by pid with the n key from stdin
export -f bb
unshare -rpfm --mount-proc bash <<'EOS'
fakeproc() {
printf 'cpu  100 5 50 1000 20 3 4 0 0 0\ncpu0 100 5 50 1000 20 3 4 0 0 0\nintr 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '   8       0 sda 12345 6789 1234567 8901 2345 6789 123456 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
mount --bind ds0 /proc/diskstats
}
fakeproc2() {
printf 'cpu  150 5 80 1100 25 3 6 0 0 0\ncpu0 150 5 80 1100 25 3 6 0 0 0\nintr 1\n' > st0
printf '5001.25 4001.00\n' > up0
printf '   8       0 sda 12445 6789 1235567 8901 2445 6789 123956 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
}
fakemp() {
printf 'cpu  300 10 150 3000 60 9 12 0 5 0\ncpu0 100 5 50 1000 20 3 4 0 2 0\ncpu1 200 5 100 2000 40 6 8 0 3 0\nintr 5000 1 2 3\nctxt 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        100        200   IO-APIC   1-edge      i8042\nNMI:          3          4   Non-maskable interrupts\n LOC:       1000       2000   Local timer interrupts\n' > intr0
mount --bind intr0 /proc/interrupts
printf '                    CPU0       CPU1\n          HI:          1          2\n       TIMER:        100        200\n      NET_RX:         10         20\n       SCHED:       5000       6000\n' > soft0
mount --bind soft0 /proc/softirqs
}
fakemp2() {
printf 'cpu  400 10 250 3200 70 12 18 0 5 0\ncpu0 150 5 90 1100 25 4 6 0 2 0\ncpu1 250 5 160 2100 45 8 12 0 3 0\nintr 5600 1 2 3\n' > st0
printf '5001.25 4001.00\n' > up0
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        150        260   IO-APIC   1-edge      i8042\nNMI:          5          6   Non-maskable interrupts\n LOC:       1500       2600   Local timer interrupts\n' > intr0
printf '                    CPU0       CPU1\n          HI:          2          3\n       TIMER:        150        260\n      NET_RX:         15         25\n       SCHED:       5300       6400\n' > soft0
}
fakemp3() {
printf 'cpu  500 10 300 3300 80 15 20 0 5 0\ncpu0 200 5 120 1150 30 5 7 0 2 0\ncpu1 300 5 180 2150 50 10 13 0 3 0\nintr 6000 1 2 3\n' > st0
printf '5002.25 4002.00\n' > up0
}
fakevm() {
printf 'cpu  100 10 50 1000 20 3 4 5 6 7\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 5000 1 2 3\nctxt 123456\nbtime 1\nprocesses 99\nprocs_running 3\nprocs_blocked 2\n' > st0
mount --bind st0 /proc/stat
printf 'nr_free_pages 1\npswpin 10\npswpout 20\npgpgin 3000\npgpgout 4000\npgfault 1\n' > vm0
mount --bind vm0 /proc/vmstat
printf 'MemTotal:       16000000 kB\nMemFree:         8000000 kB\nBuffers:           50000 kB\nCached:          3000000 kB\nSwapCached:            0 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nSReclaimable:     200000 kB\n' > mi0
mount --bind mi0 /proc/meminfo
}
fakevm2() {
printf 'cpu  200 20 100 1100 50 6 8 5 10 8\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 9000 1 2 3\nctxt 223456\nprocs_running 1\nprocs_blocked 0\n' > st0
printf 'nr_free_pages 1\npswpin 100\npswpout 220\npgpgin 93000\npgpgout 4400000\n' > vm0
printf 'MemTotal:       16000000 kB\nMemFree:         7000000 kB\nBuffers:           60000 kB\nCached:          3100000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1400000 kB\nSReclaimable:     300000 kB\n' > mi0
}
nmroot() {
mkdir -p fp/net fp/sys/fs
printf 'Linux version 6.1.0 (x@y) #1 SMP\n' > fp/version
printf 'cpu  1000 100 500 8000 200 50 25 0 0 0\ncpu0 1000 100 500 8000 200 50 25 0 0 0\nintr 123456 10 20 30\nctxt 987654\nbtime 1\nprocesses 4321\nprocs_running 1\n' > fp/stat
printf '0.10 0.20 0.30 2/345 6789\n' > fp/loadavg
printf 'Inter-|   Receive                                                |  Transmit\n face |bytes    packets errs drop fifo frame compressed multicast|bytes    packets errs drop fifo colls carrier compressed\n    lo: 1000000      100    0    0    0     0          0         0  1000000      100    0    0    0     0       0          0\n  eth0: 5000000    5000    0    0    0     0          0         0  2000000     2000    0    0    0     0       0          0\n' > fp/net/dev
printf 'MemTotal:       16000000 kB\nMemFree:         4000000 kB\nBuffers:          500000 kB\nCached:          2000000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nDirty:              1234 kB\nWriteback:            56 kB\nSlab:             300000 kB\n' > fp/meminfo
printf '   8       0 sda 100 0 2000 0 50 0 800 0 0 0 0\n   8       1 sda1 10 0 200 0 5 0 80 0 0 0 0\n   8       2 sda2 10 0 200 0 5 0 80 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n' > fp/diskstats
printf '3000\t0\t9000000\n' > fp/sys/fs/file-nr
}
# feedfifo FILE PREFIX N: FILE (in fp) becomes a FIFO that hands out PREFIX1.. PREFIXN, one per open
feedfifo() {
rm -f "fp/$1"
mkfifo "fp/$1"
( for i in $(seq 1 $3); do cat "$2$i" > "fp/$1"; sleep 0.05; done; sleep 30 ) &
}
# fakepid PID PPID COMM STATE UTIME STIME RSS CPU ARGS...: fp/PID with stat, cmdline, smaps
fakepid() {
d=fp/$1; mkdir -p $d
printf '%s (%s) %s %s 1 1 0 -1 0 0 0 0 0 %s %s 0 0 20 0 1 0 100 1000000 %s 0 0 0 0 0 0 0 0 0 0 0 0 0 17 %s 0 0 0 0 0\n' "$1" "$3" "$4" "$2" "$5" "$6" "$7" "$8" > $d/stat
shift 8
if [ $# -gt 0 ]; then printf '%s\0' "$@" > $d/cmdline; else : > $d/cmdline; fi
}
# toproot: fp with /proc/stat (1 cpu + 2 cpus), meminfo, loadavg and a few processes
toproot() {
mkdir -p fp
printf 'cpu  1000 100 500 8000 200 50 25 0 0 0\ncpu0 600 60 300 4000 100 30 15 0 0 0\ncpu1 400 40 200 4000 100 20 10 0 0 0\nintr 1\n' > fp/stat
printf 'MemTotal:       16000000 kB\nMemFree:         4000000 kB\nMemShared:          1000 kB\nShmem:              2000 kB\nBuffers:          500000 kB\nCached:          2000000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nDirty:              1234 kB\nWriteback:            56 kB\nAnonPages:       3000000 kB\nMapped:           400000 kB\nSlab:             300000 kB\n' > fp/meminfo
printf '0.10 0.20 0.30 2/345 6789\n' > fp/loadavg
fakepid 1 0 init S 10 5 4000 0 /sbin/init splash
fakepid 20 1 bash S 100 50 30000 1 -bash
fakepid 300 20 sleeper R 5000 1000 123456 0 /usr/bin/sleeper 100 --flag
fakepid 4000 20 kthreadd S 0 0 0 0
fakepid 55555 300 worker D 20 20 9999999 0 /opt/app/worker one two
}
toproot
mount --bind fp /proc
printf 'n' | timeout 20 bb top -bn1 -d 0.1 | sed -E 's/ +/ /g' | sed -n 5,9p
EOS
## top sorts by time with the t key from stdin
export -f bb
unshare -rpfm --mount-proc bash <<'EOS'
fakeproc() {
printf 'cpu  100 5 50 1000 20 3 4 0 0 0\ncpu0 100 5 50 1000 20 3 4 0 0 0\nintr 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '   8       0 sda 12345 6789 1234567 8901 2345 6789 123456 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
mount --bind ds0 /proc/diskstats
}
fakeproc2() {
printf 'cpu  150 5 80 1100 25 3 6 0 0 0\ncpu0 150 5 80 1100 25 3 6 0 0 0\nintr 1\n' > st0
printf '5001.25 4001.00\n' > up0
printf '   8       0 sda 12445 6789 1235567 8901 2445 6789 123956 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
}
fakemp() {
printf 'cpu  300 10 150 3000 60 9 12 0 5 0\ncpu0 100 5 50 1000 20 3 4 0 2 0\ncpu1 200 5 100 2000 40 6 8 0 3 0\nintr 5000 1 2 3\nctxt 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        100        200   IO-APIC   1-edge      i8042\nNMI:          3          4   Non-maskable interrupts\n LOC:       1000       2000   Local timer interrupts\n' > intr0
mount --bind intr0 /proc/interrupts
printf '                    CPU0       CPU1\n          HI:          1          2\n       TIMER:        100        200\n      NET_RX:         10         20\n       SCHED:       5000       6000\n' > soft0
mount --bind soft0 /proc/softirqs
}
fakemp2() {
printf 'cpu  400 10 250 3200 70 12 18 0 5 0\ncpu0 150 5 90 1100 25 4 6 0 2 0\ncpu1 250 5 160 2100 45 8 12 0 3 0\nintr 5600 1 2 3\n' > st0
printf '5001.25 4001.00\n' > up0
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        150        260   IO-APIC   1-edge      i8042\nNMI:          5          6   Non-maskable interrupts\n LOC:       1500       2600   Local timer interrupts\n' > intr0
printf '                    CPU0       CPU1\n          HI:          2          3\n       TIMER:        150        260\n      NET_RX:         15         25\n       SCHED:       5300       6400\n' > soft0
}
fakemp3() {
printf 'cpu  500 10 300 3300 80 15 20 0 5 0\ncpu0 200 5 120 1150 30 5 7 0 2 0\ncpu1 300 5 180 2150 50 10 13 0 3 0\nintr 6000 1 2 3\n' > st0
printf '5002.25 4002.00\n' > up0
}
fakevm() {
printf 'cpu  100 10 50 1000 20 3 4 5 6 7\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 5000 1 2 3\nctxt 123456\nbtime 1\nprocesses 99\nprocs_running 3\nprocs_blocked 2\n' > st0
mount --bind st0 /proc/stat
printf 'nr_free_pages 1\npswpin 10\npswpout 20\npgpgin 3000\npgpgout 4000\npgfault 1\n' > vm0
mount --bind vm0 /proc/vmstat
printf 'MemTotal:       16000000 kB\nMemFree:         8000000 kB\nBuffers:           50000 kB\nCached:          3000000 kB\nSwapCached:            0 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nSReclaimable:     200000 kB\n' > mi0
mount --bind mi0 /proc/meminfo
}
fakevm2() {
printf 'cpu  200 20 100 1100 50 6 8 5 10 8\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 9000 1 2 3\nctxt 223456\nprocs_running 1\nprocs_blocked 0\n' > st0
printf 'nr_free_pages 1\npswpin 100\npswpout 220\npgpgin 93000\npgpgout 4400000\n' > vm0
printf 'MemTotal:       16000000 kB\nMemFree:         7000000 kB\nBuffers:           60000 kB\nCached:          3100000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1400000 kB\nSReclaimable:     300000 kB\n' > mi0
}
nmroot() {
mkdir -p fp/net fp/sys/fs
printf 'Linux version 6.1.0 (x@y) #1 SMP\n' > fp/version
printf 'cpu  1000 100 500 8000 200 50 25 0 0 0\ncpu0 1000 100 500 8000 200 50 25 0 0 0\nintr 123456 10 20 30\nctxt 987654\nbtime 1\nprocesses 4321\nprocs_running 1\n' > fp/stat
printf '0.10 0.20 0.30 2/345 6789\n' > fp/loadavg
printf 'Inter-|   Receive                                                |  Transmit\n face |bytes    packets errs drop fifo frame compressed multicast|bytes    packets errs drop fifo colls carrier compressed\n    lo: 1000000      100    0    0    0     0          0         0  1000000      100    0    0    0     0       0          0\n  eth0: 5000000    5000    0    0    0     0          0         0  2000000     2000    0    0    0     0       0          0\n' > fp/net/dev
printf 'MemTotal:       16000000 kB\nMemFree:         4000000 kB\nBuffers:          500000 kB\nCached:          2000000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nDirty:              1234 kB\nWriteback:            56 kB\nSlab:             300000 kB\n' > fp/meminfo
printf '   8       0 sda 100 0 2000 0 50 0 800 0 0 0 0\n   8       1 sda1 10 0 200 0 5 0 80 0 0 0 0\n   8       2 sda2 10 0 200 0 5 0 80 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n' > fp/diskstats
printf '3000\t0\t9000000\n' > fp/sys/fs/file-nr
}
# feedfifo FILE PREFIX N: FILE (in fp) becomes a FIFO that hands out PREFIX1.. PREFIXN, one per open
feedfifo() {
rm -f "fp/$1"
mkfifo "fp/$1"
( for i in $(seq 1 $3); do cat "$2$i" > "fp/$1"; sleep 0.05; done; sleep 30 ) &
}
# fakepid PID PPID COMM STATE UTIME STIME RSS CPU ARGS...: fp/PID with stat, cmdline, smaps
fakepid() {
d=fp/$1; mkdir -p $d
printf '%s (%s) %s %s 1 1 0 -1 0 0 0 0 0 %s %s 0 0 20 0 1 0 100 1000000 %s 0 0 0 0 0 0 0 0 0 0 0 0 0 17 %s 0 0 0 0 0\n' "$1" "$3" "$4" "$2" "$5" "$6" "$7" "$8" > $d/stat
shift 8
if [ $# -gt 0 ]; then printf '%s\0' "$@" > $d/cmdline; else : > $d/cmdline; fi
}
# toproot: fp with /proc/stat (1 cpu + 2 cpus), meminfo, loadavg and a few processes
toproot() {
mkdir -p fp
printf 'cpu  1000 100 500 8000 200 50 25 0 0 0\ncpu0 600 60 300 4000 100 30 15 0 0 0\ncpu1 400 40 200 4000 100 20 10 0 0 0\nintr 1\n' > fp/stat
printf 'MemTotal:       16000000 kB\nMemFree:         4000000 kB\nMemShared:          1000 kB\nShmem:              2000 kB\nBuffers:          500000 kB\nCached:          2000000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nDirty:              1234 kB\nWriteback:            56 kB\nAnonPages:       3000000 kB\nMapped:           400000 kB\nSlab:             300000 kB\n' > fp/meminfo
printf '0.10 0.20 0.30 2/345 6789\n' > fp/loadavg
fakepid 1 0 init S 10 5 4000 0 /sbin/init splash
fakepid 20 1 bash S 100 50 30000 1 -bash
fakepid 300 20 sleeper R 5000 1000 123456 0 /usr/bin/sleeper 100 --flag
fakepid 4000 20 kthreadd S 0 0 0 0
fakepid 55555 300 worker D 20 20 9999999 0 /opt/app/worker one two
}
toproot
mount --bind fp /proc
printf 't' | timeout 20 bb top -bn1 -d 0.1 | sed -E 's/ +/ /g' | sed -n 5,9p
EOS
## top reverse sort with the r key
export -f bb
unshare -rpfm --mount-proc bash <<'EOS'
fakeproc() {
printf 'cpu  100 5 50 1000 20 3 4 0 0 0\ncpu0 100 5 50 1000 20 3 4 0 0 0\nintr 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '   8       0 sda 12345 6789 1234567 8901 2345 6789 123456 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
mount --bind ds0 /proc/diskstats
}
fakeproc2() {
printf 'cpu  150 5 80 1100 25 3 6 0 0 0\ncpu0 150 5 80 1100 25 3 6 0 0 0\nintr 1\n' > st0
printf '5001.25 4001.00\n' > up0
printf '   8       0 sda 12445 6789 1235567 8901 2445 6789 123956 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
}
fakemp() {
printf 'cpu  300 10 150 3000 60 9 12 0 5 0\ncpu0 100 5 50 1000 20 3 4 0 2 0\ncpu1 200 5 100 2000 40 6 8 0 3 0\nintr 5000 1 2 3\nctxt 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        100        200   IO-APIC   1-edge      i8042\nNMI:          3          4   Non-maskable interrupts\n LOC:       1000       2000   Local timer interrupts\n' > intr0
mount --bind intr0 /proc/interrupts
printf '                    CPU0       CPU1\n          HI:          1          2\n       TIMER:        100        200\n      NET_RX:         10         20\n       SCHED:       5000       6000\n' > soft0
mount --bind soft0 /proc/softirqs
}
fakemp2() {
printf 'cpu  400 10 250 3200 70 12 18 0 5 0\ncpu0 150 5 90 1100 25 4 6 0 2 0\ncpu1 250 5 160 2100 45 8 12 0 3 0\nintr 5600 1 2 3\n' > st0
printf '5001.25 4001.00\n' > up0
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        150        260   IO-APIC   1-edge      i8042\nNMI:          5          6   Non-maskable interrupts\n LOC:       1500       2600   Local timer interrupts\n' > intr0
printf '                    CPU0       CPU1\n          HI:          2          3\n       TIMER:        150        260\n      NET_RX:         15         25\n       SCHED:       5300       6400\n' > soft0
}
fakemp3() {
printf 'cpu  500 10 300 3300 80 15 20 0 5 0\ncpu0 200 5 120 1150 30 5 7 0 2 0\ncpu1 300 5 180 2150 50 10 13 0 3 0\nintr 6000 1 2 3\n' > st0
printf '5002.25 4002.00\n' > up0
}
fakevm() {
printf 'cpu  100 10 50 1000 20 3 4 5 6 7\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 5000 1 2 3\nctxt 123456\nbtime 1\nprocesses 99\nprocs_running 3\nprocs_blocked 2\n' > st0
mount --bind st0 /proc/stat
printf 'nr_free_pages 1\npswpin 10\npswpout 20\npgpgin 3000\npgpgout 4000\npgfault 1\n' > vm0
mount --bind vm0 /proc/vmstat
printf 'MemTotal:       16000000 kB\nMemFree:         8000000 kB\nBuffers:           50000 kB\nCached:          3000000 kB\nSwapCached:            0 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nSReclaimable:     200000 kB\n' > mi0
mount --bind mi0 /proc/meminfo
}
fakevm2() {
printf 'cpu  200 20 100 1100 50 6 8 5 10 8\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 9000 1 2 3\nctxt 223456\nprocs_running 1\nprocs_blocked 0\n' > st0
printf 'nr_free_pages 1\npswpin 100\npswpout 220\npgpgin 93000\npgpgout 4400000\n' > vm0
printf 'MemTotal:       16000000 kB\nMemFree:         7000000 kB\nBuffers:           60000 kB\nCached:          3100000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1400000 kB\nSReclaimable:     300000 kB\n' > mi0
}
nmroot() {
mkdir -p fp/net fp/sys/fs
printf 'Linux version 6.1.0 (x@y) #1 SMP\n' > fp/version
printf 'cpu  1000 100 500 8000 200 50 25 0 0 0\ncpu0 1000 100 500 8000 200 50 25 0 0 0\nintr 123456 10 20 30\nctxt 987654\nbtime 1\nprocesses 4321\nprocs_running 1\n' > fp/stat
printf '0.10 0.20 0.30 2/345 6789\n' > fp/loadavg
printf 'Inter-|   Receive                                                |  Transmit\n face |bytes    packets errs drop fifo frame compressed multicast|bytes    packets errs drop fifo colls carrier compressed\n    lo: 1000000      100    0    0    0     0          0         0  1000000      100    0    0    0     0       0          0\n  eth0: 5000000    5000    0    0    0     0          0         0  2000000     2000    0    0    0     0       0          0\n' > fp/net/dev
printf 'MemTotal:       16000000 kB\nMemFree:         4000000 kB\nBuffers:          500000 kB\nCached:          2000000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nDirty:              1234 kB\nWriteback:            56 kB\nSlab:             300000 kB\n' > fp/meminfo
printf '   8       0 sda 100 0 2000 0 50 0 800 0 0 0 0\n   8       1 sda1 10 0 200 0 5 0 80 0 0 0 0\n   8       2 sda2 10 0 200 0 5 0 80 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n' > fp/diskstats
printf '3000\t0\t9000000\n' > fp/sys/fs/file-nr
}
# feedfifo FILE PREFIX N: FILE (in fp) becomes a FIFO that hands out PREFIX1.. PREFIXN, one per open
feedfifo() {
rm -f "fp/$1"
mkfifo "fp/$1"
( for i in $(seq 1 $3); do cat "$2$i" > "fp/$1"; sleep 0.05; done; sleep 30 ) &
}
# fakepid PID PPID COMM STATE UTIME STIME RSS CPU ARGS...: fp/PID with stat, cmdline, smaps
fakepid() {
d=fp/$1; mkdir -p $d
printf '%s (%s) %s %s 1 1 0 -1 0 0 0 0 0 %s %s 0 0 20 0 1 0 100 1000000 %s 0 0 0 0 0 0 0 0 0 0 0 0 0 17 %s 0 0 0 0 0\n' "$1" "$3" "$4" "$2" "$5" "$6" "$7" "$8" > $d/stat
shift 8
if [ $# -gt 0 ]; then printf '%s\0' "$@" > $d/cmdline; else : > $d/cmdline; fi
}
# toproot: fp with /proc/stat (1 cpu + 2 cpus), meminfo, loadavg and a few processes
toproot() {
mkdir -p fp
printf 'cpu  1000 100 500 8000 200 50 25 0 0 0\ncpu0 600 60 300 4000 100 30 15 0 0 0\ncpu1 400 40 200 4000 100 20 10 0 0 0\nintr 1\n' > fp/stat
printf 'MemTotal:       16000000 kB\nMemFree:         4000000 kB\nMemShared:          1000 kB\nShmem:              2000 kB\nBuffers:          500000 kB\nCached:          2000000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nDirty:              1234 kB\nWriteback:            56 kB\nAnonPages:       3000000 kB\nMapped:           400000 kB\nSlab:             300000 kB\n' > fp/meminfo
printf '0.10 0.20 0.30 2/345 6789\n' > fp/loadavg
fakepid 1 0 init S 10 5 4000 0 /sbin/init splash
fakepid 20 1 bash S 100 50 30000 1 -bash
fakepid 300 20 sleeper R 5000 1000 123456 0 /usr/bin/sleeper 100 --flag
fakepid 4000 20 kthreadd S 0 0 0 0
fakepid 55555 300 worker D 20 20 9999999 0 /opt/app/worker one two
}
toproot
mount --bind fp /proc
printf 'mr' | timeout 20 bb top -bn1 -d 0.1 | sed -E 's/ +/ /g' | sed -n 5,9p
EOS
## top q key quits before the first display
export -f bb
unshare -rpfm --mount-proc bash <<'EOS'
fakeproc() {
printf 'cpu  100 5 50 1000 20 3 4 0 0 0\ncpu0 100 5 50 1000 20 3 4 0 0 0\nintr 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '   8       0 sda 12345 6789 1234567 8901 2345 6789 123456 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
mount --bind ds0 /proc/diskstats
}
fakeproc2() {
printf 'cpu  150 5 80 1100 25 3 6 0 0 0\ncpu0 150 5 80 1100 25 3 6 0 0 0\nintr 1\n' > st0
printf '5001.25 4001.00\n' > up0
printf '   8       0 sda 12445 6789 1235567 8901 2445 6789 123956 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
}
fakemp() {
printf 'cpu  300 10 150 3000 60 9 12 0 5 0\ncpu0 100 5 50 1000 20 3 4 0 2 0\ncpu1 200 5 100 2000 40 6 8 0 3 0\nintr 5000 1 2 3\nctxt 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        100        200   IO-APIC   1-edge      i8042\nNMI:          3          4   Non-maskable interrupts\n LOC:       1000       2000   Local timer interrupts\n' > intr0
mount --bind intr0 /proc/interrupts
printf '                    CPU0       CPU1\n          HI:          1          2\n       TIMER:        100        200\n      NET_RX:         10         20\n       SCHED:       5000       6000\n' > soft0
mount --bind soft0 /proc/softirqs
}
fakemp2() {
printf 'cpu  400 10 250 3200 70 12 18 0 5 0\ncpu0 150 5 90 1100 25 4 6 0 2 0\ncpu1 250 5 160 2100 45 8 12 0 3 0\nintr 5600 1 2 3\n' > st0
printf '5001.25 4001.00\n' > up0
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        150        260   IO-APIC   1-edge      i8042\nNMI:          5          6   Non-maskable interrupts\n LOC:       1500       2600   Local timer interrupts\n' > intr0
printf '                    CPU0       CPU1\n          HI:          2          3\n       TIMER:        150        260\n      NET_RX:         15         25\n       SCHED:       5300       6400\n' > soft0
}
fakemp3() {
printf 'cpu  500 10 300 3300 80 15 20 0 5 0\ncpu0 200 5 120 1150 30 5 7 0 2 0\ncpu1 300 5 180 2150 50 10 13 0 3 0\nintr 6000 1 2 3\n' > st0
printf '5002.25 4002.00\n' > up0
}
fakevm() {
printf 'cpu  100 10 50 1000 20 3 4 5 6 7\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 5000 1 2 3\nctxt 123456\nbtime 1\nprocesses 99\nprocs_running 3\nprocs_blocked 2\n' > st0
mount --bind st0 /proc/stat
printf 'nr_free_pages 1\npswpin 10\npswpout 20\npgpgin 3000\npgpgout 4000\npgfault 1\n' > vm0
mount --bind vm0 /proc/vmstat
printf 'MemTotal:       16000000 kB\nMemFree:         8000000 kB\nBuffers:           50000 kB\nCached:          3000000 kB\nSwapCached:            0 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nSReclaimable:     200000 kB\n' > mi0
mount --bind mi0 /proc/meminfo
}
fakevm2() {
printf 'cpu  200 20 100 1100 50 6 8 5 10 8\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 9000 1 2 3\nctxt 223456\nprocs_running 1\nprocs_blocked 0\n' > st0
printf 'nr_free_pages 1\npswpin 100\npswpout 220\npgpgin 93000\npgpgout 4400000\n' > vm0
printf 'MemTotal:       16000000 kB\nMemFree:         7000000 kB\nBuffers:           60000 kB\nCached:          3100000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1400000 kB\nSReclaimable:     300000 kB\n' > mi0
}
nmroot() {
mkdir -p fp/net fp/sys/fs
printf 'Linux version 6.1.0 (x@y) #1 SMP\n' > fp/version
printf 'cpu  1000 100 500 8000 200 50 25 0 0 0\ncpu0 1000 100 500 8000 200 50 25 0 0 0\nintr 123456 10 20 30\nctxt 987654\nbtime 1\nprocesses 4321\nprocs_running 1\n' > fp/stat
printf '0.10 0.20 0.30 2/345 6789\n' > fp/loadavg
printf 'Inter-|   Receive                                                |  Transmit\n face |bytes    packets errs drop fifo frame compressed multicast|bytes    packets errs drop fifo colls carrier compressed\n    lo: 1000000      100    0    0    0     0          0         0  1000000      100    0    0    0     0       0          0\n  eth0: 5000000    5000    0    0    0     0          0         0  2000000     2000    0    0    0     0       0          0\n' > fp/net/dev
printf 'MemTotal:       16000000 kB\nMemFree:         4000000 kB\nBuffers:          500000 kB\nCached:          2000000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nDirty:              1234 kB\nWriteback:            56 kB\nSlab:             300000 kB\n' > fp/meminfo
printf '   8       0 sda 100 0 2000 0 50 0 800 0 0 0 0\n   8       1 sda1 10 0 200 0 5 0 80 0 0 0 0\n   8       2 sda2 10 0 200 0 5 0 80 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n' > fp/diskstats
printf '3000\t0\t9000000\n' > fp/sys/fs/file-nr
}
# feedfifo FILE PREFIX N: FILE (in fp) becomes a FIFO that hands out PREFIX1.. PREFIXN, one per open
feedfifo() {
rm -f "fp/$1"
mkfifo "fp/$1"
( for i in $(seq 1 $3); do cat "$2$i" > "fp/$1"; sleep 0.05; done; sleep 30 ) &
}
# fakepid PID PPID COMM STATE UTIME STIME RSS CPU ARGS...: fp/PID with stat, cmdline, smaps
fakepid() {
d=fp/$1; mkdir -p $d
printf '%s (%s) %s %s 1 1 0 -1 0 0 0 0 0 %s %s 0 0 20 0 1 0 100 1000000 %s 0 0 0 0 0 0 0 0 0 0 0 0 0 17 %s 0 0 0 0 0\n' "$1" "$3" "$4" "$2" "$5" "$6" "$7" "$8" > $d/stat
shift 8
if [ $# -gt 0 ]; then printf '%s\0' "$@" > $d/cmdline; else : > $d/cmdline; fi
}
# toproot: fp with /proc/stat (1 cpu + 2 cpus), meminfo, loadavg and a few processes
toproot() {
mkdir -p fp
printf 'cpu  1000 100 500 8000 200 50 25 0 0 0\ncpu0 600 60 300 4000 100 30 15 0 0 0\ncpu1 400 40 200 4000 100 20 10 0 0 0\nintr 1\n' > fp/stat
printf 'MemTotal:       16000000 kB\nMemFree:         4000000 kB\nMemShared:          1000 kB\nShmem:              2000 kB\nBuffers:          500000 kB\nCached:          2000000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nDirty:              1234 kB\nWriteback:            56 kB\nAnonPages:       3000000 kB\nMapped:           400000 kB\nSlab:             300000 kB\n' > fp/meminfo
printf '0.10 0.20 0.30 2/345 6789\n' > fp/loadavg
fakepid 1 0 init S 10 5 4000 0 /sbin/init splash
fakepid 20 1 bash S 100 50 30000 1 -bash
fakepid 300 20 sleeper R 5000 1000 123456 0 /usr/bin/sleeper 100 --flag
fakepid 4000 20 kthreadd S 0 0 0 0
fakepid 55555 300 worker D 20 20 9999999 0 /opt/app/worker one two
}
toproot
mount --bind fp /proc
printf 'q' | timeout 20 bb top -b -d 0.1 | wc -c
EOS
## top per cpu lines with the 1 key
export -f bb
unshare -rpfm --mount-proc bash <<'EOS'
fakeproc() {
printf 'cpu  100 5 50 1000 20 3 4 0 0 0\ncpu0 100 5 50 1000 20 3 4 0 0 0\nintr 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '   8       0 sda 12345 6789 1234567 8901 2345 6789 123456 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
mount --bind ds0 /proc/diskstats
}
fakeproc2() {
printf 'cpu  150 5 80 1100 25 3 6 0 0 0\ncpu0 150 5 80 1100 25 3 6 0 0 0\nintr 1\n' > st0
printf '5001.25 4001.00\n' > up0
printf '   8       0 sda 12445 6789 1235567 8901 2445 6789 123956 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
}
fakemp() {
printf 'cpu  300 10 150 3000 60 9 12 0 5 0\ncpu0 100 5 50 1000 20 3 4 0 2 0\ncpu1 200 5 100 2000 40 6 8 0 3 0\nintr 5000 1 2 3\nctxt 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        100        200   IO-APIC   1-edge      i8042\nNMI:          3          4   Non-maskable interrupts\n LOC:       1000       2000   Local timer interrupts\n' > intr0
mount --bind intr0 /proc/interrupts
printf '                    CPU0       CPU1\n          HI:          1          2\n       TIMER:        100        200\n      NET_RX:         10         20\n       SCHED:       5000       6000\n' > soft0
mount --bind soft0 /proc/softirqs
}
fakemp2() {
printf 'cpu  400 10 250 3200 70 12 18 0 5 0\ncpu0 150 5 90 1100 25 4 6 0 2 0\ncpu1 250 5 160 2100 45 8 12 0 3 0\nintr 5600 1 2 3\n' > st0
printf '5001.25 4001.00\n' > up0
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        150        260   IO-APIC   1-edge      i8042\nNMI:          5          6   Non-maskable interrupts\n LOC:       1500       2600   Local timer interrupts\n' > intr0
printf '                    CPU0       CPU1\n          HI:          2          3\n       TIMER:        150        260\n      NET_RX:         15         25\n       SCHED:       5300       6400\n' > soft0
}
fakemp3() {
printf 'cpu  500 10 300 3300 80 15 20 0 5 0\ncpu0 200 5 120 1150 30 5 7 0 2 0\ncpu1 300 5 180 2150 50 10 13 0 3 0\nintr 6000 1 2 3\n' > st0
printf '5002.25 4002.00\n' > up0
}
fakevm() {
printf 'cpu  100 10 50 1000 20 3 4 5 6 7\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 5000 1 2 3\nctxt 123456\nbtime 1\nprocesses 99\nprocs_running 3\nprocs_blocked 2\n' > st0
mount --bind st0 /proc/stat
printf 'nr_free_pages 1\npswpin 10\npswpout 20\npgpgin 3000\npgpgout 4000\npgfault 1\n' > vm0
mount --bind vm0 /proc/vmstat
printf 'MemTotal:       16000000 kB\nMemFree:         8000000 kB\nBuffers:           50000 kB\nCached:          3000000 kB\nSwapCached:            0 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nSReclaimable:     200000 kB\n' > mi0
mount --bind mi0 /proc/meminfo
}
fakevm2() {
printf 'cpu  200 20 100 1100 50 6 8 5 10 8\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 9000 1 2 3\nctxt 223456\nprocs_running 1\nprocs_blocked 0\n' > st0
printf 'nr_free_pages 1\npswpin 100\npswpout 220\npgpgin 93000\npgpgout 4400000\n' > vm0
printf 'MemTotal:       16000000 kB\nMemFree:         7000000 kB\nBuffers:           60000 kB\nCached:          3100000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1400000 kB\nSReclaimable:     300000 kB\n' > mi0
}
nmroot() {
mkdir -p fp/net fp/sys/fs
printf 'Linux version 6.1.0 (x@y) #1 SMP\n' > fp/version
printf 'cpu  1000 100 500 8000 200 50 25 0 0 0\ncpu0 1000 100 500 8000 200 50 25 0 0 0\nintr 123456 10 20 30\nctxt 987654\nbtime 1\nprocesses 4321\nprocs_running 1\n' > fp/stat
printf '0.10 0.20 0.30 2/345 6789\n' > fp/loadavg
printf 'Inter-|   Receive                                                |  Transmit\n face |bytes    packets errs drop fifo frame compressed multicast|bytes    packets errs drop fifo colls carrier compressed\n    lo: 1000000      100    0    0    0     0          0         0  1000000      100    0    0    0     0       0          0\n  eth0: 5000000    5000    0    0    0     0          0         0  2000000     2000    0    0    0     0       0          0\n' > fp/net/dev
printf 'MemTotal:       16000000 kB\nMemFree:         4000000 kB\nBuffers:          500000 kB\nCached:          2000000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nDirty:              1234 kB\nWriteback:            56 kB\nSlab:             300000 kB\n' > fp/meminfo
printf '   8       0 sda 100 0 2000 0 50 0 800 0 0 0 0\n   8       1 sda1 10 0 200 0 5 0 80 0 0 0 0\n   8       2 sda2 10 0 200 0 5 0 80 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n' > fp/diskstats
printf '3000\t0\t9000000\n' > fp/sys/fs/file-nr
}
# feedfifo FILE PREFIX N: FILE (in fp) becomes a FIFO that hands out PREFIX1.. PREFIXN, one per open
feedfifo() {
rm -f "fp/$1"
mkfifo "fp/$1"
( for i in $(seq 1 $3); do cat "$2$i" > "fp/$1"; sleep 0.05; done; sleep 30 ) &
}
# fakepid PID PPID COMM STATE UTIME STIME RSS CPU ARGS...: fp/PID with stat, cmdline, smaps
fakepid() {
d=fp/$1; mkdir -p $d
printf '%s (%s) %s %s 1 1 0 -1 0 0 0 0 0 %s %s 0 0 20 0 1 0 100 1000000 %s 0 0 0 0 0 0 0 0 0 0 0 0 0 17 %s 0 0 0 0 0\n' "$1" "$3" "$4" "$2" "$5" "$6" "$7" "$8" > $d/stat
shift 8
if [ $# -gt 0 ]; then printf '%s\0' "$@" > $d/cmdline; else : > $d/cmdline; fi
}
# toproot: fp with /proc/stat (1 cpu + 2 cpus), meminfo, loadavg and a few processes
toproot() {
mkdir -p fp
printf 'cpu  1000 100 500 8000 200 50 25 0 0 0\ncpu0 600 60 300 4000 100 30 15 0 0 0\ncpu1 400 40 200 4000 100 20 10 0 0 0\nintr 1\n' > fp/stat
printf 'MemTotal:       16000000 kB\nMemFree:         4000000 kB\nMemShared:          1000 kB\nShmem:              2000 kB\nBuffers:          500000 kB\nCached:          2000000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nDirty:              1234 kB\nWriteback:            56 kB\nAnonPages:       3000000 kB\nMapped:           400000 kB\nSlab:             300000 kB\n' > fp/meminfo
printf '0.10 0.20 0.30 2/345 6789\n' > fp/loadavg
fakepid 1 0 init S 10 5 4000 0 /sbin/init splash
fakepid 20 1 bash S 100 50 30000 1 -bash
fakepid 300 20 sleeper R 5000 1000 123456 0 /usr/bin/sleeper 100 --flag
fakepid 4000 20 kthreadd S 0 0 0 0
fakepid 55555 300 worker D 20 20 9999999 0 /opt/app/worker one two
}
toproot
mount --bind fp /proc
printf '1' | timeout 20 bb top -bn1 -d 0.1 | sed -n 1,5p
EOS
## top per cpu lines toggled twice
export -f bb
unshare -rpfm --mount-proc bash <<'EOS'
fakeproc() {
printf 'cpu  100 5 50 1000 20 3 4 0 0 0\ncpu0 100 5 50 1000 20 3 4 0 0 0\nintr 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '   8       0 sda 12345 6789 1234567 8901 2345 6789 123456 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
mount --bind ds0 /proc/diskstats
}
fakeproc2() {
printf 'cpu  150 5 80 1100 25 3 6 0 0 0\ncpu0 150 5 80 1100 25 3 6 0 0 0\nintr 1\n' > st0
printf '5001.25 4001.00\n' > up0
printf '   8       0 sda 12445 6789 1235567 8901 2445 6789 123956 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
}
fakemp() {
printf 'cpu  300 10 150 3000 60 9 12 0 5 0\ncpu0 100 5 50 1000 20 3 4 0 2 0\ncpu1 200 5 100 2000 40 6 8 0 3 0\nintr 5000 1 2 3\nctxt 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        100        200   IO-APIC   1-edge      i8042\nNMI:          3          4   Non-maskable interrupts\n LOC:       1000       2000   Local timer interrupts\n' > intr0
mount --bind intr0 /proc/interrupts
printf '                    CPU0       CPU1\n          HI:          1          2\n       TIMER:        100        200\n      NET_RX:         10         20\n       SCHED:       5000       6000\n' > soft0
mount --bind soft0 /proc/softirqs
}
fakemp2() {
printf 'cpu  400 10 250 3200 70 12 18 0 5 0\ncpu0 150 5 90 1100 25 4 6 0 2 0\ncpu1 250 5 160 2100 45 8 12 0 3 0\nintr 5600 1 2 3\n' > st0
printf '5001.25 4001.00\n' > up0
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        150        260   IO-APIC   1-edge      i8042\nNMI:          5          6   Non-maskable interrupts\n LOC:       1500       2600   Local timer interrupts\n' > intr0
printf '                    CPU0       CPU1\n          HI:          2          3\n       TIMER:        150        260\n      NET_RX:         15         25\n       SCHED:       5300       6400\n' > soft0
}
fakemp3() {
printf 'cpu  500 10 300 3300 80 15 20 0 5 0\ncpu0 200 5 120 1150 30 5 7 0 2 0\ncpu1 300 5 180 2150 50 10 13 0 3 0\nintr 6000 1 2 3\n' > st0
printf '5002.25 4002.00\n' > up0
}
fakevm() {
printf 'cpu  100 10 50 1000 20 3 4 5 6 7\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 5000 1 2 3\nctxt 123456\nbtime 1\nprocesses 99\nprocs_running 3\nprocs_blocked 2\n' > st0
mount --bind st0 /proc/stat
printf 'nr_free_pages 1\npswpin 10\npswpout 20\npgpgin 3000\npgpgout 4000\npgfault 1\n' > vm0
mount --bind vm0 /proc/vmstat
printf 'MemTotal:       16000000 kB\nMemFree:         8000000 kB\nBuffers:           50000 kB\nCached:          3000000 kB\nSwapCached:            0 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nSReclaimable:     200000 kB\n' > mi0
mount --bind mi0 /proc/meminfo
}
fakevm2() {
printf 'cpu  200 20 100 1100 50 6 8 5 10 8\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 9000 1 2 3\nctxt 223456\nprocs_running 1\nprocs_blocked 0\n' > st0
printf 'nr_free_pages 1\npswpin 100\npswpout 220\npgpgin 93000\npgpgout 4400000\n' > vm0
printf 'MemTotal:       16000000 kB\nMemFree:         7000000 kB\nBuffers:           60000 kB\nCached:          3100000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1400000 kB\nSReclaimable:     300000 kB\n' > mi0
}
nmroot() {
mkdir -p fp/net fp/sys/fs
printf 'Linux version 6.1.0 (x@y) #1 SMP\n' > fp/version
printf 'cpu  1000 100 500 8000 200 50 25 0 0 0\ncpu0 1000 100 500 8000 200 50 25 0 0 0\nintr 123456 10 20 30\nctxt 987654\nbtime 1\nprocesses 4321\nprocs_running 1\n' > fp/stat
printf '0.10 0.20 0.30 2/345 6789\n' > fp/loadavg
printf 'Inter-|   Receive                                                |  Transmit\n face |bytes    packets errs drop fifo frame compressed multicast|bytes    packets errs drop fifo colls carrier compressed\n    lo: 1000000      100    0    0    0     0          0         0  1000000      100    0    0    0     0       0          0\n  eth0: 5000000    5000    0    0    0     0          0         0  2000000     2000    0    0    0     0       0          0\n' > fp/net/dev
printf 'MemTotal:       16000000 kB\nMemFree:         4000000 kB\nBuffers:          500000 kB\nCached:          2000000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nDirty:              1234 kB\nWriteback:            56 kB\nSlab:             300000 kB\n' > fp/meminfo
printf '   8       0 sda 100 0 2000 0 50 0 800 0 0 0 0\n   8       1 sda1 10 0 200 0 5 0 80 0 0 0 0\n   8       2 sda2 10 0 200 0 5 0 80 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n' > fp/diskstats
printf '3000\t0\t9000000\n' > fp/sys/fs/file-nr
}
# feedfifo FILE PREFIX N: FILE (in fp) becomes a FIFO that hands out PREFIX1.. PREFIXN, one per open
feedfifo() {
rm -f "fp/$1"
mkfifo "fp/$1"
( for i in $(seq 1 $3); do cat "$2$i" > "fp/$1"; sleep 0.05; done; sleep 30 ) &
}
# fakepid PID PPID COMM STATE UTIME STIME RSS CPU ARGS...: fp/PID with stat, cmdline, smaps
fakepid() {
d=fp/$1; mkdir -p $d
printf '%s (%s) %s %s 1 1 0 -1 0 0 0 0 0 %s %s 0 0 20 0 1 0 100 1000000 %s 0 0 0 0 0 0 0 0 0 0 0 0 0 17 %s 0 0 0 0 0\n' "$1" "$3" "$4" "$2" "$5" "$6" "$7" "$8" > $d/stat
shift 8
if [ $# -gt 0 ]; then printf '%s\0' "$@" > $d/cmdline; else : > $d/cmdline; fi
}
# toproot: fp with /proc/stat (1 cpu + 2 cpus), meminfo, loadavg and a few processes
toproot() {
mkdir -p fp
printf 'cpu  1000 100 500 8000 200 50 25 0 0 0\ncpu0 600 60 300 4000 100 30 15 0 0 0\ncpu1 400 40 200 4000 100 20 10 0 0 0\nintr 1\n' > fp/stat
printf 'MemTotal:       16000000 kB\nMemFree:         4000000 kB\nMemShared:          1000 kB\nShmem:              2000 kB\nBuffers:          500000 kB\nCached:          2000000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nDirty:              1234 kB\nWriteback:            56 kB\nAnonPages:       3000000 kB\nMapped:           400000 kB\nSlab:             300000 kB\n' > fp/meminfo
printf '0.10 0.20 0.30 2/345 6789\n' > fp/loadavg
fakepid 1 0 init S 10 5 4000 0 /sbin/init splash
fakepid 20 1 bash S 100 50 30000 1 -bash
fakepid 300 20 sleeper R 5000 1000 123456 0 /usr/bin/sleeper 100 --flag
fakepid 4000 20 kthreadd S 0 0 0 0
fakepid 55555 300 worker D 20 20 9999999 0 /opt/app/worker one two
}
toproot
mount --bind fp /proc
printf '11' | timeout 20 bb top -bn1 -d 0.1 | sed -n 1,4p
EOS
## top c key shows cpus too
export -f bb
unshare -rpfm --mount-proc bash <<'EOS'
fakeproc() {
printf 'cpu  100 5 50 1000 20 3 4 0 0 0\ncpu0 100 5 50 1000 20 3 4 0 0 0\nintr 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '   8       0 sda 12345 6789 1234567 8901 2345 6789 123456 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
mount --bind ds0 /proc/diskstats
}
fakeproc2() {
printf 'cpu  150 5 80 1100 25 3 6 0 0 0\ncpu0 150 5 80 1100 25 3 6 0 0 0\nintr 1\n' > st0
printf '5001.25 4001.00\n' > up0
printf '   8       0 sda 12445 6789 1235567 8901 2445 6789 123956 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
}
fakemp() {
printf 'cpu  300 10 150 3000 60 9 12 0 5 0\ncpu0 100 5 50 1000 20 3 4 0 2 0\ncpu1 200 5 100 2000 40 6 8 0 3 0\nintr 5000 1 2 3\nctxt 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        100        200   IO-APIC   1-edge      i8042\nNMI:          3          4   Non-maskable interrupts\n LOC:       1000       2000   Local timer interrupts\n' > intr0
mount --bind intr0 /proc/interrupts
printf '                    CPU0       CPU1\n          HI:          1          2\n       TIMER:        100        200\n      NET_RX:         10         20\n       SCHED:       5000       6000\n' > soft0
mount --bind soft0 /proc/softirqs
}
fakemp2() {
printf 'cpu  400 10 250 3200 70 12 18 0 5 0\ncpu0 150 5 90 1100 25 4 6 0 2 0\ncpu1 250 5 160 2100 45 8 12 0 3 0\nintr 5600 1 2 3\n' > st0
printf '5001.25 4001.00\n' > up0
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        150        260   IO-APIC   1-edge      i8042\nNMI:          5          6   Non-maskable interrupts\n LOC:       1500       2600   Local timer interrupts\n' > intr0
printf '                    CPU0       CPU1\n          HI:          2          3\n       TIMER:        150        260\n      NET_RX:         15         25\n       SCHED:       5300       6400\n' > soft0
}
fakemp3() {
printf 'cpu  500 10 300 3300 80 15 20 0 5 0\ncpu0 200 5 120 1150 30 5 7 0 2 0\ncpu1 300 5 180 2150 50 10 13 0 3 0\nintr 6000 1 2 3\n' > st0
printf '5002.25 4002.00\n' > up0
}
fakevm() {
printf 'cpu  100 10 50 1000 20 3 4 5 6 7\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 5000 1 2 3\nctxt 123456\nbtime 1\nprocesses 99\nprocs_running 3\nprocs_blocked 2\n' > st0
mount --bind st0 /proc/stat
printf 'nr_free_pages 1\npswpin 10\npswpout 20\npgpgin 3000\npgpgout 4000\npgfault 1\n' > vm0
mount --bind vm0 /proc/vmstat
printf 'MemTotal:       16000000 kB\nMemFree:         8000000 kB\nBuffers:           50000 kB\nCached:          3000000 kB\nSwapCached:            0 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nSReclaimable:     200000 kB\n' > mi0
mount --bind mi0 /proc/meminfo
}
fakevm2() {
printf 'cpu  200 20 100 1100 50 6 8 5 10 8\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 9000 1 2 3\nctxt 223456\nprocs_running 1\nprocs_blocked 0\n' > st0
printf 'nr_free_pages 1\npswpin 100\npswpout 220\npgpgin 93000\npgpgout 4400000\n' > vm0
printf 'MemTotal:       16000000 kB\nMemFree:         7000000 kB\nBuffers:           60000 kB\nCached:          3100000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1400000 kB\nSReclaimable:     300000 kB\n' > mi0
}
nmroot() {
mkdir -p fp/net fp/sys/fs
printf 'Linux version 6.1.0 (x@y) #1 SMP\n' > fp/version
printf 'cpu  1000 100 500 8000 200 50 25 0 0 0\ncpu0 1000 100 500 8000 200 50 25 0 0 0\nintr 123456 10 20 30\nctxt 987654\nbtime 1\nprocesses 4321\nprocs_running 1\n' > fp/stat
printf '0.10 0.20 0.30 2/345 6789\n' > fp/loadavg
printf 'Inter-|   Receive                                                |  Transmit\n face |bytes    packets errs drop fifo frame compressed multicast|bytes    packets errs drop fifo colls carrier compressed\n    lo: 1000000      100    0    0    0     0          0         0  1000000      100    0    0    0     0       0          0\n  eth0: 5000000    5000    0    0    0     0          0         0  2000000     2000    0    0    0     0       0          0\n' > fp/net/dev
printf 'MemTotal:       16000000 kB\nMemFree:         4000000 kB\nBuffers:          500000 kB\nCached:          2000000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nDirty:              1234 kB\nWriteback:            56 kB\nSlab:             300000 kB\n' > fp/meminfo
printf '   8       0 sda 100 0 2000 0 50 0 800 0 0 0 0\n   8       1 sda1 10 0 200 0 5 0 80 0 0 0 0\n   8       2 sda2 10 0 200 0 5 0 80 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n' > fp/diskstats
printf '3000\t0\t9000000\n' > fp/sys/fs/file-nr
}
# feedfifo FILE PREFIX N: FILE (in fp) becomes a FIFO that hands out PREFIX1.. PREFIXN, one per open
feedfifo() {
rm -f "fp/$1"
mkfifo "fp/$1"
( for i in $(seq 1 $3); do cat "$2$i" > "fp/$1"; sleep 0.05; done; sleep 30 ) &
}
# fakepid PID PPID COMM STATE UTIME STIME RSS CPU ARGS...: fp/PID with stat, cmdline, smaps
fakepid() {
d=fp/$1; mkdir -p $d
printf '%s (%s) %s %s 1 1 0 -1 0 0 0 0 0 %s %s 0 0 20 0 1 0 100 1000000 %s 0 0 0 0 0 0 0 0 0 0 0 0 0 17 %s 0 0 0 0 0\n' "$1" "$3" "$4" "$2" "$5" "$6" "$7" "$8" > $d/stat
shift 8
if [ $# -gt 0 ]; then printf '%s\0' "$@" > $d/cmdline; else : > $d/cmdline; fi
}
# toproot: fp with /proc/stat (1 cpu + 2 cpus), meminfo, loadavg and a few processes
toproot() {
mkdir -p fp
printf 'cpu  1000 100 500 8000 200 50 25 0 0 0\ncpu0 600 60 300 4000 100 30 15 0 0 0\ncpu1 400 40 200 4000 100 20 10 0 0 0\nintr 1\n' > fp/stat
printf 'MemTotal:       16000000 kB\nMemFree:         4000000 kB\nMemShared:          1000 kB\nShmem:              2000 kB\nBuffers:          500000 kB\nCached:          2000000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nDirty:              1234 kB\nWriteback:            56 kB\nAnonPages:       3000000 kB\nMapped:           400000 kB\nSlab:             300000 kB\n' > fp/meminfo
printf '0.10 0.20 0.30 2/345 6789\n' > fp/loadavg
fakepid 1 0 init S 10 5 4000 0 /sbin/init splash
fakepid 20 1 bash S 100 50 30000 1 -bash
fakepid 300 20 sleeper R 5000 1000 123456 0 /usr/bin/sleeper 100 --flag
fakepid 4000 20 kthreadd S 0 0 0 0
fakepid 55555 300 worker D 20 20 9999999 0 /opt/app/worker one two
}
toproot
mount --bind fp /proc
printf 'c' | timeout 20 bb top -bn1 -d 0.1 | sed -n 2,3p
EOS
## top -m memory view
export -f bb
unshare -rpfm --mount-proc bash <<'EOS'
fakeproc() {
printf 'cpu  100 5 50 1000 20 3 4 0 0 0\ncpu0 100 5 50 1000 20 3 4 0 0 0\nintr 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '   8       0 sda 12345 6789 1234567 8901 2345 6789 123456 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
mount --bind ds0 /proc/diskstats
}
fakeproc2() {
printf 'cpu  150 5 80 1100 25 3 6 0 0 0\ncpu0 150 5 80 1100 25 3 6 0 0 0\nintr 1\n' > st0
printf '5001.25 4001.00\n' > up0
printf '   8       0 sda 12445 6789 1235567 8901 2445 6789 123956 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
}
fakemp() {
printf 'cpu  300 10 150 3000 60 9 12 0 5 0\ncpu0 100 5 50 1000 20 3 4 0 2 0\ncpu1 200 5 100 2000 40 6 8 0 3 0\nintr 5000 1 2 3\nctxt 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        100        200   IO-APIC   1-edge      i8042\nNMI:          3          4   Non-maskable interrupts\n LOC:       1000       2000   Local timer interrupts\n' > intr0
mount --bind intr0 /proc/interrupts
printf '                    CPU0       CPU1\n          HI:          1          2\n       TIMER:        100        200\n      NET_RX:         10         20\n       SCHED:       5000       6000\n' > soft0
mount --bind soft0 /proc/softirqs
}
fakemp2() {
printf 'cpu  400 10 250 3200 70 12 18 0 5 0\ncpu0 150 5 90 1100 25 4 6 0 2 0\ncpu1 250 5 160 2100 45 8 12 0 3 0\nintr 5600 1 2 3\n' > st0
printf '5001.25 4001.00\n' > up0
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        150        260   IO-APIC   1-edge      i8042\nNMI:          5          6   Non-maskable interrupts\n LOC:       1500       2600   Local timer interrupts\n' > intr0
printf '                    CPU0       CPU1\n          HI:          2          3\n       TIMER:        150        260\n      NET_RX:         15         25\n       SCHED:       5300       6400\n' > soft0
}
fakemp3() {
printf 'cpu  500 10 300 3300 80 15 20 0 5 0\ncpu0 200 5 120 1150 30 5 7 0 2 0\ncpu1 300 5 180 2150 50 10 13 0 3 0\nintr 6000 1 2 3\n' > st0
printf '5002.25 4002.00\n' > up0
}
fakevm() {
printf 'cpu  100 10 50 1000 20 3 4 5 6 7\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 5000 1 2 3\nctxt 123456\nbtime 1\nprocesses 99\nprocs_running 3\nprocs_blocked 2\n' > st0
mount --bind st0 /proc/stat
printf 'nr_free_pages 1\npswpin 10\npswpout 20\npgpgin 3000\npgpgout 4000\npgfault 1\n' > vm0
mount --bind vm0 /proc/vmstat
printf 'MemTotal:       16000000 kB\nMemFree:         8000000 kB\nBuffers:           50000 kB\nCached:          3000000 kB\nSwapCached:            0 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nSReclaimable:     200000 kB\n' > mi0
mount --bind mi0 /proc/meminfo
}
fakevm2() {
printf 'cpu  200 20 100 1100 50 6 8 5 10 8\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 9000 1 2 3\nctxt 223456\nprocs_running 1\nprocs_blocked 0\n' > st0
printf 'nr_free_pages 1\npswpin 100\npswpout 220\npgpgin 93000\npgpgout 4400000\n' > vm0
printf 'MemTotal:       16000000 kB\nMemFree:         7000000 kB\nBuffers:           60000 kB\nCached:          3100000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1400000 kB\nSReclaimable:     300000 kB\n' > mi0
}
nmroot() {
mkdir -p fp/net fp/sys/fs
printf 'Linux version 6.1.0 (x@y) #1 SMP\n' > fp/version
printf 'cpu  1000 100 500 8000 200 50 25 0 0 0\ncpu0 1000 100 500 8000 200 50 25 0 0 0\nintr 123456 10 20 30\nctxt 987654\nbtime 1\nprocesses 4321\nprocs_running 1\n' > fp/stat
printf '0.10 0.20 0.30 2/345 6789\n' > fp/loadavg
printf 'Inter-|   Receive                                                |  Transmit\n face |bytes    packets errs drop fifo frame compressed multicast|bytes    packets errs drop fifo colls carrier compressed\n    lo: 1000000      100    0    0    0     0          0         0  1000000      100    0    0    0     0       0          0\n  eth0: 5000000    5000    0    0    0     0          0         0  2000000     2000    0    0    0     0       0          0\n' > fp/net/dev
printf 'MemTotal:       16000000 kB\nMemFree:         4000000 kB\nBuffers:          500000 kB\nCached:          2000000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nDirty:              1234 kB\nWriteback:            56 kB\nSlab:             300000 kB\n' > fp/meminfo
printf '   8       0 sda 100 0 2000 0 50 0 800 0 0 0 0\n   8       1 sda1 10 0 200 0 5 0 80 0 0 0 0\n   8       2 sda2 10 0 200 0 5 0 80 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n' > fp/diskstats
printf '3000\t0\t9000000\n' > fp/sys/fs/file-nr
}
# feedfifo FILE PREFIX N: FILE (in fp) becomes a FIFO that hands out PREFIX1.. PREFIXN, one per open
feedfifo() {
rm -f "fp/$1"
mkfifo "fp/$1"
( for i in $(seq 1 $3); do cat "$2$i" > "fp/$1"; sleep 0.05; done; sleep 30 ) &
}
# fakepid PID PPID COMM STATE UTIME STIME RSS CPU ARGS...: fp/PID with stat, cmdline, smaps
fakepid() {
d=fp/$1; mkdir -p $d
printf '%s (%s) %s %s 1 1 0 -1 0 0 0 0 0 %s %s 0 0 20 0 1 0 100 1000000 %s 0 0 0 0 0 0 0 0 0 0 0 0 0 17 %s 0 0 0 0 0\n' "$1" "$3" "$4" "$2" "$5" "$6" "$7" "$8" > $d/stat
shift 8
if [ $# -gt 0 ]; then printf '%s\0' "$@" > $d/cmdline; else : > $d/cmdline; fi
}
# toproot: fp with /proc/stat (1 cpu + 2 cpus), meminfo, loadavg and a few processes
toproot() {
mkdir -p fp
printf 'cpu  1000 100 500 8000 200 50 25 0 0 0\ncpu0 600 60 300 4000 100 30 15 0 0 0\ncpu1 400 40 200 4000 100 20 10 0 0 0\nintr 1\n' > fp/stat
printf 'MemTotal:       16000000 kB\nMemFree:         4000000 kB\nMemShared:          1000 kB\nShmem:              2000 kB\nBuffers:          500000 kB\nCached:          2000000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nDirty:              1234 kB\nWriteback:            56 kB\nAnonPages:       3000000 kB\nMapped:           400000 kB\nSlab:             300000 kB\n' > fp/meminfo
printf '0.10 0.20 0.30 2/345 6789\n' > fp/loadavg
fakepid 1 0 init S 10 5 4000 0 /sbin/init splash
fakepid 20 1 bash S 100 50 30000 1 -bash
fakepid 300 20 sleeper R 5000 1000 123456 0 /usr/bin/sleeper 100 --flag
fakepid 4000 20 kthreadd S 0 0 0 0
fakepid 55555 300 worker D 20 20 9999999 0 /opt/app/worker one two
}
toproot
mount --bind fp /proc
timeout 20 bb top -mbn1 -d 0.1 2>&1 | head -8
EOS
## top s key memory view
export -f bb
unshare -rpfm --mount-proc bash <<'EOS'
fakeproc() {
printf 'cpu  100 5 50 1000 20 3 4 0 0 0\ncpu0 100 5 50 1000 20 3 4 0 0 0\nintr 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '   8       0 sda 12345 6789 1234567 8901 2345 6789 123456 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
mount --bind ds0 /proc/diskstats
}
fakeproc2() {
printf 'cpu  150 5 80 1100 25 3 6 0 0 0\ncpu0 150 5 80 1100 25 3 6 0 0 0\nintr 1\n' > st0
printf '5001.25 4001.00\n' > up0
printf '   8       0 sda 12445 6789 1235567 8901 2445 6789 123956 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
}
fakemp() {
printf 'cpu  300 10 150 3000 60 9 12 0 5 0\ncpu0 100 5 50 1000 20 3 4 0 2 0\ncpu1 200 5 100 2000 40 6 8 0 3 0\nintr 5000 1 2 3\nctxt 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        100        200   IO-APIC   1-edge      i8042\nNMI:          3          4   Non-maskable interrupts\n LOC:       1000       2000   Local timer interrupts\n' > intr0
mount --bind intr0 /proc/interrupts
printf '                    CPU0       CPU1\n          HI:          1          2\n       TIMER:        100        200\n      NET_RX:         10         20\n       SCHED:       5000       6000\n' > soft0
mount --bind soft0 /proc/softirqs
}
fakemp2() {
printf 'cpu  400 10 250 3200 70 12 18 0 5 0\ncpu0 150 5 90 1100 25 4 6 0 2 0\ncpu1 250 5 160 2100 45 8 12 0 3 0\nintr 5600 1 2 3\n' > st0
printf '5001.25 4001.00\n' > up0
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        150        260   IO-APIC   1-edge      i8042\nNMI:          5          6   Non-maskable interrupts\n LOC:       1500       2600   Local timer interrupts\n' > intr0
printf '                    CPU0       CPU1\n          HI:          2          3\n       TIMER:        150        260\n      NET_RX:         15         25\n       SCHED:       5300       6400\n' > soft0
}
fakemp3() {
printf 'cpu  500 10 300 3300 80 15 20 0 5 0\ncpu0 200 5 120 1150 30 5 7 0 2 0\ncpu1 300 5 180 2150 50 10 13 0 3 0\nintr 6000 1 2 3\n' > st0
printf '5002.25 4002.00\n' > up0
}
fakevm() {
printf 'cpu  100 10 50 1000 20 3 4 5 6 7\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 5000 1 2 3\nctxt 123456\nbtime 1\nprocesses 99\nprocs_running 3\nprocs_blocked 2\n' > st0
mount --bind st0 /proc/stat
printf 'nr_free_pages 1\npswpin 10\npswpout 20\npgpgin 3000\npgpgout 4000\npgfault 1\n' > vm0
mount --bind vm0 /proc/vmstat
printf 'MemTotal:       16000000 kB\nMemFree:         8000000 kB\nBuffers:           50000 kB\nCached:          3000000 kB\nSwapCached:            0 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nSReclaimable:     200000 kB\n' > mi0
mount --bind mi0 /proc/meminfo
}
fakevm2() {
printf 'cpu  200 20 100 1100 50 6 8 5 10 8\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 9000 1 2 3\nctxt 223456\nprocs_running 1\nprocs_blocked 0\n' > st0
printf 'nr_free_pages 1\npswpin 100\npswpout 220\npgpgin 93000\npgpgout 4400000\n' > vm0
printf 'MemTotal:       16000000 kB\nMemFree:         7000000 kB\nBuffers:           60000 kB\nCached:          3100000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1400000 kB\nSReclaimable:     300000 kB\n' > mi0
}
nmroot() {
mkdir -p fp/net fp/sys/fs
printf 'Linux version 6.1.0 (x@y) #1 SMP\n' > fp/version
printf 'cpu  1000 100 500 8000 200 50 25 0 0 0\ncpu0 1000 100 500 8000 200 50 25 0 0 0\nintr 123456 10 20 30\nctxt 987654\nbtime 1\nprocesses 4321\nprocs_running 1\n' > fp/stat
printf '0.10 0.20 0.30 2/345 6789\n' > fp/loadavg
printf 'Inter-|   Receive                                                |  Transmit\n face |bytes    packets errs drop fifo frame compressed multicast|bytes    packets errs drop fifo colls carrier compressed\n    lo: 1000000      100    0    0    0     0          0         0  1000000      100    0    0    0     0       0          0\n  eth0: 5000000    5000    0    0    0     0          0         0  2000000     2000    0    0    0     0       0          0\n' > fp/net/dev
printf 'MemTotal:       16000000 kB\nMemFree:         4000000 kB\nBuffers:          500000 kB\nCached:          2000000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nDirty:              1234 kB\nWriteback:            56 kB\nSlab:             300000 kB\n' > fp/meminfo
printf '   8       0 sda 100 0 2000 0 50 0 800 0 0 0 0\n   8       1 sda1 10 0 200 0 5 0 80 0 0 0 0\n   8       2 sda2 10 0 200 0 5 0 80 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n' > fp/diskstats
printf '3000\t0\t9000000\n' > fp/sys/fs/file-nr
}
# feedfifo FILE PREFIX N: FILE (in fp) becomes a FIFO that hands out PREFIX1.. PREFIXN, one per open
feedfifo() {
rm -f "fp/$1"
mkfifo "fp/$1"
( for i in $(seq 1 $3); do cat "$2$i" > "fp/$1"; sleep 0.05; done; sleep 30 ) &
}
# fakepid PID PPID COMM STATE UTIME STIME RSS CPU ARGS...: fp/PID with stat, cmdline, smaps
fakepid() {
d=fp/$1; mkdir -p $d
printf '%s (%s) %s %s 1 1 0 -1 0 0 0 0 0 %s %s 0 0 20 0 1 0 100 1000000 %s 0 0 0 0 0 0 0 0 0 0 0 0 0 17 %s 0 0 0 0 0\n' "$1" "$3" "$4" "$2" "$5" "$6" "$7" "$8" > $d/stat
shift 8
if [ $# -gt 0 ]; then printf '%s\0' "$@" > $d/cmdline; else : > $d/cmdline; fi
}
# toproot: fp with /proc/stat (1 cpu + 2 cpus), meminfo, loadavg and a few processes
toproot() {
mkdir -p fp
printf 'cpu  1000 100 500 8000 200 50 25 0 0 0\ncpu0 600 60 300 4000 100 30 15 0 0 0\ncpu1 400 40 200 4000 100 20 10 0 0 0\nintr 1\n' > fp/stat
printf 'MemTotal:       16000000 kB\nMemFree:         4000000 kB\nMemShared:          1000 kB\nShmem:              2000 kB\nBuffers:          500000 kB\nCached:          2000000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nDirty:              1234 kB\nWriteback:            56 kB\nAnonPages:       3000000 kB\nMapped:           400000 kB\nSlab:             300000 kB\n' > fp/meminfo
printf '0.10 0.20 0.30 2/345 6789\n' > fp/loadavg
fakepid 1 0 init S 10 5 4000 0 /sbin/init splash
fakepid 20 1 bash S 100 50 30000 1 -bash
fakepid 300 20 sleeper R 5000 1000 123456 0 /usr/bin/sleeper 100 --flag
fakepid 4000 20 kthreadd S 0 0 0 0
fakepid 55555 300 worker D 20 20 9999999 0 /opt/app/worker one two
}
toproot
mount --bind fp /proc
printf 's' | timeout 20 bb top -bn1 -d 0.1 2>&1 | head -8
EOS
## top -H threads
export -f bb
unshare -rpfm --mount-proc bash <<'EOS'
fakeproc() {
printf 'cpu  100 5 50 1000 20 3 4 0 0 0\ncpu0 100 5 50 1000 20 3 4 0 0 0\nintr 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '   8       0 sda 12345 6789 1234567 8901 2345 6789 123456 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
mount --bind ds0 /proc/diskstats
}
fakeproc2() {
printf 'cpu  150 5 80 1100 25 3 6 0 0 0\ncpu0 150 5 80 1100 25 3 6 0 0 0\nintr 1\n' > st0
printf '5001.25 4001.00\n' > up0
printf '   8       0 sda 12445 6789 1235567 8901 2445 6789 123956 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
}
fakemp() {
printf 'cpu  300 10 150 3000 60 9 12 0 5 0\ncpu0 100 5 50 1000 20 3 4 0 2 0\ncpu1 200 5 100 2000 40 6 8 0 3 0\nintr 5000 1 2 3\nctxt 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        100        200   IO-APIC   1-edge      i8042\nNMI:          3          4   Non-maskable interrupts\n LOC:       1000       2000   Local timer interrupts\n' > intr0
mount --bind intr0 /proc/interrupts
printf '                    CPU0       CPU1\n          HI:          1          2\n       TIMER:        100        200\n      NET_RX:         10         20\n       SCHED:       5000       6000\n' > soft0
mount --bind soft0 /proc/softirqs
}
fakemp2() {
printf 'cpu  400 10 250 3200 70 12 18 0 5 0\ncpu0 150 5 90 1100 25 4 6 0 2 0\ncpu1 250 5 160 2100 45 8 12 0 3 0\nintr 5600 1 2 3\n' > st0
printf '5001.25 4001.00\n' > up0
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        150        260   IO-APIC   1-edge      i8042\nNMI:          5          6   Non-maskable interrupts\n LOC:       1500       2600   Local timer interrupts\n' > intr0
printf '                    CPU0       CPU1\n          HI:          2          3\n       TIMER:        150        260\n      NET_RX:         15         25\n       SCHED:       5300       6400\n' > soft0
}
fakemp3() {
printf 'cpu  500 10 300 3300 80 15 20 0 5 0\ncpu0 200 5 120 1150 30 5 7 0 2 0\ncpu1 300 5 180 2150 50 10 13 0 3 0\nintr 6000 1 2 3\n' > st0
printf '5002.25 4002.00\n' > up0
}
fakevm() {
printf 'cpu  100 10 50 1000 20 3 4 5 6 7\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 5000 1 2 3\nctxt 123456\nbtime 1\nprocesses 99\nprocs_running 3\nprocs_blocked 2\n' > st0
mount --bind st0 /proc/stat
printf 'nr_free_pages 1\npswpin 10\npswpout 20\npgpgin 3000\npgpgout 4000\npgfault 1\n' > vm0
mount --bind vm0 /proc/vmstat
printf 'MemTotal:       16000000 kB\nMemFree:         8000000 kB\nBuffers:           50000 kB\nCached:          3000000 kB\nSwapCached:            0 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nSReclaimable:     200000 kB\n' > mi0
mount --bind mi0 /proc/meminfo
}
fakevm2() {
printf 'cpu  200 20 100 1100 50 6 8 5 10 8\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 9000 1 2 3\nctxt 223456\nprocs_running 1\nprocs_blocked 0\n' > st0
printf 'nr_free_pages 1\npswpin 100\npswpout 220\npgpgin 93000\npgpgout 4400000\n' > vm0
printf 'MemTotal:       16000000 kB\nMemFree:         7000000 kB\nBuffers:           60000 kB\nCached:          3100000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1400000 kB\nSReclaimable:     300000 kB\n' > mi0
}
nmroot() {
mkdir -p fp/net fp/sys/fs
printf 'Linux version 6.1.0 (x@y) #1 SMP\n' > fp/version
printf 'cpu  1000 100 500 8000 200 50 25 0 0 0\ncpu0 1000 100 500 8000 200 50 25 0 0 0\nintr 123456 10 20 30\nctxt 987654\nbtime 1\nprocesses 4321\nprocs_running 1\n' > fp/stat
printf '0.10 0.20 0.30 2/345 6789\n' > fp/loadavg
printf 'Inter-|   Receive                                                |  Transmit\n face |bytes    packets errs drop fifo frame compressed multicast|bytes    packets errs drop fifo colls carrier compressed\n    lo: 1000000      100    0    0    0     0          0         0  1000000      100    0    0    0     0       0          0\n  eth0: 5000000    5000    0    0    0     0          0         0  2000000     2000    0    0    0     0       0          0\n' > fp/net/dev
printf 'MemTotal:       16000000 kB\nMemFree:         4000000 kB\nBuffers:          500000 kB\nCached:          2000000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nDirty:              1234 kB\nWriteback:            56 kB\nSlab:             300000 kB\n' > fp/meminfo
printf '   8       0 sda 100 0 2000 0 50 0 800 0 0 0 0\n   8       1 sda1 10 0 200 0 5 0 80 0 0 0 0\n   8       2 sda2 10 0 200 0 5 0 80 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n' > fp/diskstats
printf '3000\t0\t9000000\n' > fp/sys/fs/file-nr
}
# feedfifo FILE PREFIX N: FILE (in fp) becomes a FIFO that hands out PREFIX1.. PREFIXN, one per open
feedfifo() {
rm -f "fp/$1"
mkfifo "fp/$1"
( for i in $(seq 1 $3); do cat "$2$i" > "fp/$1"; sleep 0.05; done; sleep 30 ) &
}
# fakepid PID PPID COMM STATE UTIME STIME RSS CPU ARGS...: fp/PID with stat, cmdline, smaps
fakepid() {
d=fp/$1; mkdir -p $d
printf '%s (%s) %s %s 1 1 0 -1 0 0 0 0 0 %s %s 0 0 20 0 1 0 100 1000000 %s 0 0 0 0 0 0 0 0 0 0 0 0 0 17 %s 0 0 0 0 0\n' "$1" "$3" "$4" "$2" "$5" "$6" "$7" "$8" > $d/stat
shift 8
if [ $# -gt 0 ]; then printf '%s\0' "$@" > $d/cmdline; else : > $d/cmdline; fi
}
# toproot: fp with /proc/stat (1 cpu + 2 cpus), meminfo, loadavg and a few processes
toproot() {
mkdir -p fp
printf 'cpu  1000 100 500 8000 200 50 25 0 0 0\ncpu0 600 60 300 4000 100 30 15 0 0 0\ncpu1 400 40 200 4000 100 20 10 0 0 0\nintr 1\n' > fp/stat
printf 'MemTotal:       16000000 kB\nMemFree:         4000000 kB\nMemShared:          1000 kB\nShmem:              2000 kB\nBuffers:          500000 kB\nCached:          2000000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nDirty:              1234 kB\nWriteback:            56 kB\nAnonPages:       3000000 kB\nMapped:           400000 kB\nSlab:             300000 kB\n' > fp/meminfo
printf '0.10 0.20 0.30 2/345 6789\n' > fp/loadavg
fakepid 1 0 init S 10 5 4000 0 /sbin/init splash
fakepid 20 1 bash S 100 50 30000 1 -bash
fakepid 300 20 sleeper R 5000 1000 123456 0 /usr/bin/sleeper 100 --flag
fakepid 4000 20 kthreadd S 0 0 0 0
fakepid 55555 300 worker D 20 20 9999999 0 /opt/app/worker one two
}
toproot
mount --bind fp /proc
timeout 20 bb top -Hbn1 -d 0.1 2>&1 | sed -E 's/ +/ /g' | head -6
EOS
## top h key toggles threads
export -f bb
unshare -rpfm --mount-proc bash <<'EOS'
fakeproc() {
printf 'cpu  100 5 50 1000 20 3 4 0 0 0\ncpu0 100 5 50 1000 20 3 4 0 0 0\nintr 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '   8       0 sda 12345 6789 1234567 8901 2345 6789 123456 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
mount --bind ds0 /proc/diskstats
}
fakeproc2() {
printf 'cpu  150 5 80 1100 25 3 6 0 0 0\ncpu0 150 5 80 1100 25 3 6 0 0 0\nintr 1\n' > st0
printf '5001.25 4001.00\n' > up0
printf '   8       0 sda 12445 6789 1235567 8901 2445 6789 123956 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
}
fakemp() {
printf 'cpu  300 10 150 3000 60 9 12 0 5 0\ncpu0 100 5 50 1000 20 3 4 0 2 0\ncpu1 200 5 100 2000 40 6 8 0 3 0\nintr 5000 1 2 3\nctxt 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        100        200   IO-APIC   1-edge      i8042\nNMI:          3          4   Non-maskable interrupts\n LOC:       1000       2000   Local timer interrupts\n' > intr0
mount --bind intr0 /proc/interrupts
printf '                    CPU0       CPU1\n          HI:          1          2\n       TIMER:        100        200\n      NET_RX:         10         20\n       SCHED:       5000       6000\n' > soft0
mount --bind soft0 /proc/softirqs
}
fakemp2() {
printf 'cpu  400 10 250 3200 70 12 18 0 5 0\ncpu0 150 5 90 1100 25 4 6 0 2 0\ncpu1 250 5 160 2100 45 8 12 0 3 0\nintr 5600 1 2 3\n' > st0
printf '5001.25 4001.00\n' > up0
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        150        260   IO-APIC   1-edge      i8042\nNMI:          5          6   Non-maskable interrupts\n LOC:       1500       2600   Local timer interrupts\n' > intr0
printf '                    CPU0       CPU1\n          HI:          2          3\n       TIMER:        150        260\n      NET_RX:         15         25\n       SCHED:       5300       6400\n' > soft0
}
fakemp3() {
printf 'cpu  500 10 300 3300 80 15 20 0 5 0\ncpu0 200 5 120 1150 30 5 7 0 2 0\ncpu1 300 5 180 2150 50 10 13 0 3 0\nintr 6000 1 2 3\n' > st0
printf '5002.25 4002.00\n' > up0
}
fakevm() {
printf 'cpu  100 10 50 1000 20 3 4 5 6 7\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 5000 1 2 3\nctxt 123456\nbtime 1\nprocesses 99\nprocs_running 3\nprocs_blocked 2\n' > st0
mount --bind st0 /proc/stat
printf 'nr_free_pages 1\npswpin 10\npswpout 20\npgpgin 3000\npgpgout 4000\npgfault 1\n' > vm0
mount --bind vm0 /proc/vmstat
printf 'MemTotal:       16000000 kB\nMemFree:         8000000 kB\nBuffers:           50000 kB\nCached:          3000000 kB\nSwapCached:            0 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nSReclaimable:     200000 kB\n' > mi0
mount --bind mi0 /proc/meminfo
}
fakevm2() {
printf 'cpu  200 20 100 1100 50 6 8 5 10 8\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 9000 1 2 3\nctxt 223456\nprocs_running 1\nprocs_blocked 0\n' > st0
printf 'nr_free_pages 1\npswpin 100\npswpout 220\npgpgin 93000\npgpgout 4400000\n' > vm0
printf 'MemTotal:       16000000 kB\nMemFree:         7000000 kB\nBuffers:           60000 kB\nCached:          3100000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1400000 kB\nSReclaimable:     300000 kB\n' > mi0
}
nmroot() {
mkdir -p fp/net fp/sys/fs
printf 'Linux version 6.1.0 (x@y) #1 SMP\n' > fp/version
printf 'cpu  1000 100 500 8000 200 50 25 0 0 0\ncpu0 1000 100 500 8000 200 50 25 0 0 0\nintr 123456 10 20 30\nctxt 987654\nbtime 1\nprocesses 4321\nprocs_running 1\n' > fp/stat
printf '0.10 0.20 0.30 2/345 6789\n' > fp/loadavg
printf 'Inter-|   Receive                                                |  Transmit\n face |bytes    packets errs drop fifo frame compressed multicast|bytes    packets errs drop fifo colls carrier compressed\n    lo: 1000000      100    0    0    0     0          0         0  1000000      100    0    0    0     0       0          0\n  eth0: 5000000    5000    0    0    0     0          0         0  2000000     2000    0    0    0     0       0          0\n' > fp/net/dev
printf 'MemTotal:       16000000 kB\nMemFree:         4000000 kB\nBuffers:          500000 kB\nCached:          2000000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nDirty:              1234 kB\nWriteback:            56 kB\nSlab:             300000 kB\n' > fp/meminfo
printf '   8       0 sda 100 0 2000 0 50 0 800 0 0 0 0\n   8       1 sda1 10 0 200 0 5 0 80 0 0 0 0\n   8       2 sda2 10 0 200 0 5 0 80 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n' > fp/diskstats
printf '3000\t0\t9000000\n' > fp/sys/fs/file-nr
}
# feedfifo FILE PREFIX N: FILE (in fp) becomes a FIFO that hands out PREFIX1.. PREFIXN, one per open
feedfifo() {
rm -f "fp/$1"
mkfifo "fp/$1"
( for i in $(seq 1 $3); do cat "$2$i" > "fp/$1"; sleep 0.05; done; sleep 30 ) &
}
# fakepid PID PPID COMM STATE UTIME STIME RSS CPU ARGS...: fp/PID with stat, cmdline, smaps
fakepid() {
d=fp/$1; mkdir -p $d
printf '%s (%s) %s %s 1 1 0 -1 0 0 0 0 0 %s %s 0 0 20 0 1 0 100 1000000 %s 0 0 0 0 0 0 0 0 0 0 0 0 0 17 %s 0 0 0 0 0\n' "$1" "$3" "$4" "$2" "$5" "$6" "$7" "$8" > $d/stat
shift 8
if [ $# -gt 0 ]; then printf '%s\0' "$@" > $d/cmdline; else : > $d/cmdline; fi
}
# toproot: fp with /proc/stat (1 cpu + 2 cpus), meminfo, loadavg and a few processes
toproot() {
mkdir -p fp
printf 'cpu  1000 100 500 8000 200 50 25 0 0 0\ncpu0 600 60 300 4000 100 30 15 0 0 0\ncpu1 400 40 200 4000 100 20 10 0 0 0\nintr 1\n' > fp/stat
printf 'MemTotal:       16000000 kB\nMemFree:         4000000 kB\nMemShared:          1000 kB\nShmem:              2000 kB\nBuffers:          500000 kB\nCached:          2000000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nDirty:              1234 kB\nWriteback:            56 kB\nAnonPages:       3000000 kB\nMapped:           400000 kB\nSlab:             300000 kB\n' > fp/meminfo
printf '0.10 0.20 0.30 2/345 6789\n' > fp/loadavg
fakepid 1 0 init S 10 5 4000 0 /sbin/init splash
fakepid 20 1 bash S 100 50 30000 1 -bash
fakepid 300 20 sleeper R 5000 1000 123456 0 /usr/bin/sleeper 100 --flag
fakepid 4000 20 kthreadd S 0 0 0 0
fakepid 55555 300 worker D 20 20 9999999 0 /opt/app/worker one two
}
toproot
mount --bind fp /proc
printf 'h' | timeout 20 bb top -bn1 -d 0.1 2>&1 | sed -E 's/ +/ /g' | sed -n 4,6p
EOS
## top changing counters give cpu percentages
export -f bb
unshare -rpfm --mount-proc bash <<'EOS'
fakeproc() {
printf 'cpu  100 5 50 1000 20 3 4 0 0 0\ncpu0 100 5 50 1000 20 3 4 0 0 0\nintr 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '   8       0 sda 12345 6789 1234567 8901 2345 6789 123456 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
mount --bind ds0 /proc/diskstats
}
fakeproc2() {
printf 'cpu  150 5 80 1100 25 3 6 0 0 0\ncpu0 150 5 80 1100 25 3 6 0 0 0\nintr 1\n' > st0
printf '5001.25 4001.00\n' > up0
printf '   8       0 sda 12445 6789 1235567 8901 2445 6789 123956 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
}
fakemp() {
printf 'cpu  300 10 150 3000 60 9 12 0 5 0\ncpu0 100 5 50 1000 20 3 4 0 2 0\ncpu1 200 5 100 2000 40 6 8 0 3 0\nintr 5000 1 2 3\nctxt 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        100        200   IO-APIC   1-edge      i8042\nNMI:          3          4   Non-maskable interrupts\n LOC:       1000       2000   Local timer interrupts\n' > intr0
mount --bind intr0 /proc/interrupts
printf '                    CPU0       CPU1\n          HI:          1          2\n       TIMER:        100        200\n      NET_RX:         10         20\n       SCHED:       5000       6000\n' > soft0
mount --bind soft0 /proc/softirqs
}
fakemp2() {
printf 'cpu  400 10 250 3200 70 12 18 0 5 0\ncpu0 150 5 90 1100 25 4 6 0 2 0\ncpu1 250 5 160 2100 45 8 12 0 3 0\nintr 5600 1 2 3\n' > st0
printf '5001.25 4001.00\n' > up0
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        150        260   IO-APIC   1-edge      i8042\nNMI:          5          6   Non-maskable interrupts\n LOC:       1500       2600   Local timer interrupts\n' > intr0
printf '                    CPU0       CPU1\n          HI:          2          3\n       TIMER:        150        260\n      NET_RX:         15         25\n       SCHED:       5300       6400\n' > soft0
}
fakemp3() {
printf 'cpu  500 10 300 3300 80 15 20 0 5 0\ncpu0 200 5 120 1150 30 5 7 0 2 0\ncpu1 300 5 180 2150 50 10 13 0 3 0\nintr 6000 1 2 3\n' > st0
printf '5002.25 4002.00\n' > up0
}
fakevm() {
printf 'cpu  100 10 50 1000 20 3 4 5 6 7\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 5000 1 2 3\nctxt 123456\nbtime 1\nprocesses 99\nprocs_running 3\nprocs_blocked 2\n' > st0
mount --bind st0 /proc/stat
printf 'nr_free_pages 1\npswpin 10\npswpout 20\npgpgin 3000\npgpgout 4000\npgfault 1\n' > vm0
mount --bind vm0 /proc/vmstat
printf 'MemTotal:       16000000 kB\nMemFree:         8000000 kB\nBuffers:           50000 kB\nCached:          3000000 kB\nSwapCached:            0 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nSReclaimable:     200000 kB\n' > mi0
mount --bind mi0 /proc/meminfo
}
fakevm2() {
printf 'cpu  200 20 100 1100 50 6 8 5 10 8\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 9000 1 2 3\nctxt 223456\nprocs_running 1\nprocs_blocked 0\n' > st0
printf 'nr_free_pages 1\npswpin 100\npswpout 220\npgpgin 93000\npgpgout 4400000\n' > vm0
printf 'MemTotal:       16000000 kB\nMemFree:         7000000 kB\nBuffers:           60000 kB\nCached:          3100000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1400000 kB\nSReclaimable:     300000 kB\n' > mi0
}
nmroot() {
mkdir -p fp/net fp/sys/fs
printf 'Linux version 6.1.0 (x@y) #1 SMP\n' > fp/version
printf 'cpu  1000 100 500 8000 200 50 25 0 0 0\ncpu0 1000 100 500 8000 200 50 25 0 0 0\nintr 123456 10 20 30\nctxt 987654\nbtime 1\nprocesses 4321\nprocs_running 1\n' > fp/stat
printf '0.10 0.20 0.30 2/345 6789\n' > fp/loadavg
printf 'Inter-|   Receive                                                |  Transmit\n face |bytes    packets errs drop fifo frame compressed multicast|bytes    packets errs drop fifo colls carrier compressed\n    lo: 1000000      100    0    0    0     0          0         0  1000000      100    0    0    0     0       0          0\n  eth0: 5000000    5000    0    0    0     0          0         0  2000000     2000    0    0    0     0       0          0\n' > fp/net/dev
printf 'MemTotal:       16000000 kB\nMemFree:         4000000 kB\nBuffers:          500000 kB\nCached:          2000000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nDirty:              1234 kB\nWriteback:            56 kB\nSlab:             300000 kB\n' > fp/meminfo
printf '   8       0 sda 100 0 2000 0 50 0 800 0 0 0 0\n   8       1 sda1 10 0 200 0 5 0 80 0 0 0 0\n   8       2 sda2 10 0 200 0 5 0 80 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n' > fp/diskstats
printf '3000\t0\t9000000\n' > fp/sys/fs/file-nr
}
# feedfifo FILE PREFIX N: FILE (in fp) becomes a FIFO that hands out PREFIX1.. PREFIXN, one per open
feedfifo() {
rm -f "fp/$1"
mkfifo "fp/$1"
( for i in $(seq 1 $3); do cat "$2$i" > "fp/$1"; sleep 0.05; done; sleep 30 ) &
}
# fakepid PID PPID COMM STATE UTIME STIME RSS CPU ARGS...: fp/PID with stat, cmdline, smaps
fakepid() {
d=fp/$1; mkdir -p $d
printf '%s (%s) %s %s 1 1 0 -1 0 0 0 0 0 %s %s 0 0 20 0 1 0 100 1000000 %s 0 0 0 0 0 0 0 0 0 0 0 0 0 17 %s 0 0 0 0 0\n' "$1" "$3" "$4" "$2" "$5" "$6" "$7" "$8" > $d/stat
shift 8
if [ $# -gt 0 ]; then printf '%s\0' "$@" > $d/cmdline; else : > $d/cmdline; fi
}
# toproot: fp with /proc/stat (1 cpu + 2 cpus), meminfo, loadavg and a few processes
toproot() {
mkdir -p fp
printf 'cpu  1000 100 500 8000 200 50 25 0 0 0\ncpu0 600 60 300 4000 100 30 15 0 0 0\ncpu1 400 40 200 4000 100 20 10 0 0 0\nintr 1\n' > fp/stat
printf 'MemTotal:       16000000 kB\nMemFree:         4000000 kB\nMemShared:          1000 kB\nShmem:              2000 kB\nBuffers:          500000 kB\nCached:          2000000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nDirty:              1234 kB\nWriteback:            56 kB\nAnonPages:       3000000 kB\nMapped:           400000 kB\nSlab:             300000 kB\n' > fp/meminfo
printf '0.10 0.20 0.30 2/345 6789\n' > fp/loadavg
fakepid 1 0 init S 10 5 4000 0 /sbin/init splash
fakepid 20 1 bash S 100 50 30000 1 -bash
fakepid 300 20 sleeper R 5000 1000 123456 0 /usr/bin/sleeper 100 --flag
fakepid 4000 20 kthreadd S 0 0 0 0
fakepid 55555 300 worker D 20 20 9999999 0 /opt/app/worker one two
}
toproot
printf 'cpu  1000 100 500 8000 200 50 25 0 0 0\ncpu0 600 60 300 4000 100 30 15 0 0 0\ncpu1 400 40 200 4000 100 20 10 0 0 0\nintr 1\n' > ss1
printf 'cpu  1100 100 600 8100 200 50 25 0 0 0\ncpu0 600 60 300 4000 100 30 15 0 0 0\ncpu1 400 40 200 4000 100 20 10 0 0 0\nintr 1\n' > ss2
printf 'cpu  1200 100 700 8200 200 50 25 0 0 0\ncpu0 600 60 300 4000 100 30 15 0 0 0\ncpu1 400 40 200 4000 100 20 10 0 0 0\nintr 1\n' > ss3
feedfifo stat ss 3
for i in 1 2 3; do printf '300 (sleeper) R 20 1 1 0 -1 0 0 0 0 0 %s %s 0 0 20 0 1 0 100 1000000 123456 0 0 0 0 0 0 0 0 0 0 0 0 0 17 0 0 0 0 0 0\n' $((5000+50*(i-1))) $((1000+30*(i-1))) > ps$i; done
feedfifo 300/stat ps 3
mount --bind fp /proc
timeout 20 bb top -bn2 -d 0.1 > o.top; sed -E 's/ +/ /g' o.top | grep -E "^CPU|sleeper"
kill $(jobs -p) 2>/dev/null; wait 2>/dev/null
EOS
## top no stdin (EOF) still shows one screen
export -f bb
unshare -rpfm --mount-proc bash <<'EOS'
fakeproc() {
printf 'cpu  100 5 50 1000 20 3 4 0 0 0\ncpu0 100 5 50 1000 20 3 4 0 0 0\nintr 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '   8       0 sda 12345 6789 1234567 8901 2345 6789 123456 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
mount --bind ds0 /proc/diskstats
}
fakeproc2() {
printf 'cpu  150 5 80 1100 25 3 6 0 0 0\ncpu0 150 5 80 1100 25 3 6 0 0 0\nintr 1\n' > st0
printf '5001.25 4001.00\n' > up0
printf '   8       0 sda 12445 6789 1235567 8901 2445 6789 123956 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
}
fakemp() {
printf 'cpu  300 10 150 3000 60 9 12 0 5 0\ncpu0 100 5 50 1000 20 3 4 0 2 0\ncpu1 200 5 100 2000 40 6 8 0 3 0\nintr 5000 1 2 3\nctxt 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        100        200   IO-APIC   1-edge      i8042\nNMI:          3          4   Non-maskable interrupts\n LOC:       1000       2000   Local timer interrupts\n' > intr0
mount --bind intr0 /proc/interrupts
printf '                    CPU0       CPU1\n          HI:          1          2\n       TIMER:        100        200\n      NET_RX:         10         20\n       SCHED:       5000       6000\n' > soft0
mount --bind soft0 /proc/softirqs
}
fakemp2() {
printf 'cpu  400 10 250 3200 70 12 18 0 5 0\ncpu0 150 5 90 1100 25 4 6 0 2 0\ncpu1 250 5 160 2100 45 8 12 0 3 0\nintr 5600 1 2 3\n' > st0
printf '5001.25 4001.00\n' > up0
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        150        260   IO-APIC   1-edge      i8042\nNMI:          5          6   Non-maskable interrupts\n LOC:       1500       2600   Local timer interrupts\n' > intr0
printf '                    CPU0       CPU1\n          HI:          2          3\n       TIMER:        150        260\n      NET_RX:         15         25\n       SCHED:       5300       6400\n' > soft0
}
fakemp3() {
printf 'cpu  500 10 300 3300 80 15 20 0 5 0\ncpu0 200 5 120 1150 30 5 7 0 2 0\ncpu1 300 5 180 2150 50 10 13 0 3 0\nintr 6000 1 2 3\n' > st0
printf '5002.25 4002.00\n' > up0
}
fakevm() {
printf 'cpu  100 10 50 1000 20 3 4 5 6 7\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 5000 1 2 3\nctxt 123456\nbtime 1\nprocesses 99\nprocs_running 3\nprocs_blocked 2\n' > st0
mount --bind st0 /proc/stat
printf 'nr_free_pages 1\npswpin 10\npswpout 20\npgpgin 3000\npgpgout 4000\npgfault 1\n' > vm0
mount --bind vm0 /proc/vmstat
printf 'MemTotal:       16000000 kB\nMemFree:         8000000 kB\nBuffers:           50000 kB\nCached:          3000000 kB\nSwapCached:            0 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nSReclaimable:     200000 kB\n' > mi0
mount --bind mi0 /proc/meminfo
}
fakevm2() {
printf 'cpu  200 20 100 1100 50 6 8 5 10 8\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 9000 1 2 3\nctxt 223456\nprocs_running 1\nprocs_blocked 0\n' > st0
printf 'nr_free_pages 1\npswpin 100\npswpout 220\npgpgin 93000\npgpgout 4400000\n' > vm0
printf 'MemTotal:       16000000 kB\nMemFree:         7000000 kB\nBuffers:           60000 kB\nCached:          3100000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1400000 kB\nSReclaimable:     300000 kB\n' > mi0
}
nmroot() {
mkdir -p fp/net fp/sys/fs
printf 'Linux version 6.1.0 (x@y) #1 SMP\n' > fp/version
printf 'cpu  1000 100 500 8000 200 50 25 0 0 0\ncpu0 1000 100 500 8000 200 50 25 0 0 0\nintr 123456 10 20 30\nctxt 987654\nbtime 1\nprocesses 4321\nprocs_running 1\n' > fp/stat
printf '0.10 0.20 0.30 2/345 6789\n' > fp/loadavg
printf 'Inter-|   Receive                                                |  Transmit\n face |bytes    packets errs drop fifo frame compressed multicast|bytes    packets errs drop fifo colls carrier compressed\n    lo: 1000000      100    0    0    0     0          0         0  1000000      100    0    0    0     0       0          0\n  eth0: 5000000    5000    0    0    0     0          0         0  2000000     2000    0    0    0     0       0          0\n' > fp/net/dev
printf 'MemTotal:       16000000 kB\nMemFree:         4000000 kB\nBuffers:          500000 kB\nCached:          2000000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nDirty:              1234 kB\nWriteback:            56 kB\nSlab:             300000 kB\n' > fp/meminfo
printf '   8       0 sda 100 0 2000 0 50 0 800 0 0 0 0\n   8       1 sda1 10 0 200 0 5 0 80 0 0 0 0\n   8       2 sda2 10 0 200 0 5 0 80 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n' > fp/diskstats
printf '3000\t0\t9000000\n' > fp/sys/fs/file-nr
}
# feedfifo FILE PREFIX N: FILE (in fp) becomes a FIFO that hands out PREFIX1.. PREFIXN, one per open
feedfifo() {
rm -f "fp/$1"
mkfifo "fp/$1"
( for i in $(seq 1 $3); do cat "$2$i" > "fp/$1"; sleep 0.05; done; sleep 30 ) &
}
# fakepid PID PPID COMM STATE UTIME STIME RSS CPU ARGS...: fp/PID with stat, cmdline, smaps
fakepid() {
d=fp/$1; mkdir -p $d
printf '%s (%s) %s %s 1 1 0 -1 0 0 0 0 0 %s %s 0 0 20 0 1 0 100 1000000 %s 0 0 0 0 0 0 0 0 0 0 0 0 0 17 %s 0 0 0 0 0\n' "$1" "$3" "$4" "$2" "$5" "$6" "$7" "$8" > $d/stat
shift 8
if [ $# -gt 0 ]; then printf '%s\0' "$@" > $d/cmdline; else : > $d/cmdline; fi
}
# toproot: fp with /proc/stat (1 cpu + 2 cpus), meminfo, loadavg and a few processes
toproot() {
mkdir -p fp
printf 'cpu  1000 100 500 8000 200 50 25 0 0 0\ncpu0 600 60 300 4000 100 30 15 0 0 0\ncpu1 400 40 200 4000 100 20 10 0 0 0\nintr 1\n' > fp/stat
printf 'MemTotal:       16000000 kB\nMemFree:         4000000 kB\nMemShared:          1000 kB\nShmem:              2000 kB\nBuffers:          500000 kB\nCached:          2000000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nDirty:              1234 kB\nWriteback:            56 kB\nAnonPages:       3000000 kB\nMapped:           400000 kB\nSlab:             300000 kB\n' > fp/meminfo
printf '0.10 0.20 0.30 2/345 6789\n' > fp/loadavg
fakepid 1 0 init S 10 5 4000 0 /sbin/init splash
fakepid 20 1 bash S 100 50 30000 1 -bash
fakepid 300 20 sleeper R 5000 1000 123456 0 /usr/bin/sleeper 100 --flag
fakepid 4000 20 kthreadd S 0 0 0 0
fakepid 55555 300 worker D 20 20 9999999 0 /opt/app/worker one two
}
toproot
mount --bind fp /proc
timeout 20 bb top -bn1 -d 0.1 < /dev/null | sed -n 1p
EOS
## top bad width environment in batch mode
export -f bb
unshare -rpfm --mount-proc bash <<'EOS'
fakeproc() {
printf 'cpu  100 5 50 1000 20 3 4 0 0 0\ncpu0 100 5 50 1000 20 3 4 0 0 0\nintr 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '   8       0 sda 12345 6789 1234567 8901 2345 6789 123456 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
mount --bind ds0 /proc/diskstats
}
fakeproc2() {
printf 'cpu  150 5 80 1100 25 3 6 0 0 0\ncpu0 150 5 80 1100 25 3 6 0 0 0\nintr 1\n' > st0
printf '5001.25 4001.00\n' > up0
printf '   8       0 sda 12445 6789 1235567 8901 2445 6789 123956 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
}
fakemp() {
printf 'cpu  300 10 150 3000 60 9 12 0 5 0\ncpu0 100 5 50 1000 20 3 4 0 2 0\ncpu1 200 5 100 2000 40 6 8 0 3 0\nintr 5000 1 2 3\nctxt 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        100        200   IO-APIC   1-edge      i8042\nNMI:          3          4   Non-maskable interrupts\n LOC:       1000       2000   Local timer interrupts\n' > intr0
mount --bind intr0 /proc/interrupts
printf '                    CPU0       CPU1\n          HI:          1          2\n       TIMER:        100        200\n      NET_RX:         10         20\n       SCHED:       5000       6000\n' > soft0
mount --bind soft0 /proc/softirqs
}
fakemp2() {
printf 'cpu  400 10 250 3200 70 12 18 0 5 0\ncpu0 150 5 90 1100 25 4 6 0 2 0\ncpu1 250 5 160 2100 45 8 12 0 3 0\nintr 5600 1 2 3\n' > st0
printf '5001.25 4001.00\n' > up0
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        150        260   IO-APIC   1-edge      i8042\nNMI:          5          6   Non-maskable interrupts\n LOC:       1500       2600   Local timer interrupts\n' > intr0
printf '                    CPU0       CPU1\n          HI:          2          3\n       TIMER:        150        260\n      NET_RX:         15         25\n       SCHED:       5300       6400\n' > soft0
}
fakemp3() {
printf 'cpu  500 10 300 3300 80 15 20 0 5 0\ncpu0 200 5 120 1150 30 5 7 0 2 0\ncpu1 300 5 180 2150 50 10 13 0 3 0\nintr 6000 1 2 3\n' > st0
printf '5002.25 4002.00\n' > up0
}
fakevm() {
printf 'cpu  100 10 50 1000 20 3 4 5 6 7\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 5000 1 2 3\nctxt 123456\nbtime 1\nprocesses 99\nprocs_running 3\nprocs_blocked 2\n' > st0
mount --bind st0 /proc/stat
printf 'nr_free_pages 1\npswpin 10\npswpout 20\npgpgin 3000\npgpgout 4000\npgfault 1\n' > vm0
mount --bind vm0 /proc/vmstat
printf 'MemTotal:       16000000 kB\nMemFree:         8000000 kB\nBuffers:           50000 kB\nCached:          3000000 kB\nSwapCached:            0 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nSReclaimable:     200000 kB\n' > mi0
mount --bind mi0 /proc/meminfo
}
fakevm2() {
printf 'cpu  200 20 100 1100 50 6 8 5 10 8\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 9000 1 2 3\nctxt 223456\nprocs_running 1\nprocs_blocked 0\n' > st0
printf 'nr_free_pages 1\npswpin 100\npswpout 220\npgpgin 93000\npgpgout 4400000\n' > vm0
printf 'MemTotal:       16000000 kB\nMemFree:         7000000 kB\nBuffers:           60000 kB\nCached:          3100000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1400000 kB\nSReclaimable:     300000 kB\n' > mi0
}
nmroot() {
mkdir -p fp/net fp/sys/fs
printf 'Linux version 6.1.0 (x@y) #1 SMP\n' > fp/version
printf 'cpu  1000 100 500 8000 200 50 25 0 0 0\ncpu0 1000 100 500 8000 200 50 25 0 0 0\nintr 123456 10 20 30\nctxt 987654\nbtime 1\nprocesses 4321\nprocs_running 1\n' > fp/stat
printf '0.10 0.20 0.30 2/345 6789\n' > fp/loadavg
printf 'Inter-|   Receive                                                |  Transmit\n face |bytes    packets errs drop fifo frame compressed multicast|bytes    packets errs drop fifo colls carrier compressed\n    lo: 1000000      100    0    0    0     0          0         0  1000000      100    0    0    0     0       0          0\n  eth0: 5000000    5000    0    0    0     0          0         0  2000000     2000    0    0    0     0       0          0\n' > fp/net/dev
printf 'MemTotal:       16000000 kB\nMemFree:         4000000 kB\nBuffers:          500000 kB\nCached:          2000000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nDirty:              1234 kB\nWriteback:            56 kB\nSlab:             300000 kB\n' > fp/meminfo
printf '   8       0 sda 100 0 2000 0 50 0 800 0 0 0 0\n   8       1 sda1 10 0 200 0 5 0 80 0 0 0 0\n   8       2 sda2 10 0 200 0 5 0 80 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n' > fp/diskstats
printf '3000\t0\t9000000\n' > fp/sys/fs/file-nr
}
# feedfifo FILE PREFIX N: FILE (in fp) becomes a FIFO that hands out PREFIX1.. PREFIXN, one per open
feedfifo() {
rm -f "fp/$1"
mkfifo "fp/$1"
( for i in $(seq 1 $3); do cat "$2$i" > "fp/$1"; sleep 0.05; done; sleep 30 ) &
}
# fakepid PID PPID COMM STATE UTIME STIME RSS CPU ARGS...: fp/PID with stat, cmdline, smaps
fakepid() {
d=fp/$1; mkdir -p $d
printf '%s (%s) %s %s 1 1 0 -1 0 0 0 0 0 %s %s 0 0 20 0 1 0 100 1000000 %s 0 0 0 0 0 0 0 0 0 0 0 0 0 17 %s 0 0 0 0 0\n' "$1" "$3" "$4" "$2" "$5" "$6" "$7" "$8" > $d/stat
shift 8
if [ $# -gt 0 ]; then printf '%s\0' "$@" > $d/cmdline; else : > $d/cmdline; fi
}
# toproot: fp with /proc/stat (1 cpu + 2 cpus), meminfo, loadavg and a few processes
toproot() {
mkdir -p fp
printf 'cpu  1000 100 500 8000 200 50 25 0 0 0\ncpu0 600 60 300 4000 100 30 15 0 0 0\ncpu1 400 40 200 4000 100 20 10 0 0 0\nintr 1\n' > fp/stat
printf 'MemTotal:       16000000 kB\nMemFree:         4000000 kB\nMemShared:          1000 kB\nShmem:              2000 kB\nBuffers:          500000 kB\nCached:          2000000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nDirty:              1234 kB\nWriteback:            56 kB\nAnonPages:       3000000 kB\nMapped:           400000 kB\nSlab:             300000 kB\n' > fp/meminfo
printf '0.10 0.20 0.30 2/345 6789\n' > fp/loadavg
fakepid 1 0 init S 10 5 4000 0 /sbin/init splash
fakepid 20 1 bash S 100 50 30000 1 -bash
fakepid 300 20 sleeper R 5000 1000 123456 0 /usr/bin/sleeper 100 --flag
fakepid 4000 20 kthreadd S 0 0 0 0
fakepid 55555 300 worker D 20 20 9999999 0 /opt/app/worker one two
}
toproot
mount --bind fp /proc
COLUMNS=20 timeout 20 bb top -bn1 -d 0.1 | sed -n 1,5p
EOS
## top batch lines are cut at 446 characters
export -f bb
unshare -rpfm --mount-proc bash <<'EOS'
fakeproc() {
printf 'cpu  100 5 50 1000 20 3 4 0 0 0\ncpu0 100 5 50 1000 20 3 4 0 0 0\nintr 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '   8       0 sda 12345 6789 1234567 8901 2345 6789 123456 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
mount --bind ds0 /proc/diskstats
}
fakeproc2() {
printf 'cpu  150 5 80 1100 25 3 6 0 0 0\ncpu0 150 5 80 1100 25 3 6 0 0 0\nintr 1\n' > st0
printf '5001.25 4001.00\n' > up0
printf '   8       0 sda 12445 6789 1235567 8901 2445 6789 123956 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
}
fakemp() {
printf 'cpu  300 10 150 3000 60 9 12 0 5 0\ncpu0 100 5 50 1000 20 3 4 0 2 0\ncpu1 200 5 100 2000 40 6 8 0 3 0\nintr 5000 1 2 3\nctxt 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        100        200   IO-APIC   1-edge      i8042\nNMI:          3          4   Non-maskable interrupts\n LOC:       1000       2000   Local timer interrupts\n' > intr0
mount --bind intr0 /proc/interrupts
printf '                    CPU0       CPU1\n          HI:          1          2\n       TIMER:        100        200\n      NET_RX:         10         20\n       SCHED:       5000       6000\n' > soft0
mount --bind soft0 /proc/softirqs
}
fakemp2() {
printf 'cpu  400 10 250 3200 70 12 18 0 5 0\ncpu0 150 5 90 1100 25 4 6 0 2 0\ncpu1 250 5 160 2100 45 8 12 0 3 0\nintr 5600 1 2 3\n' > st0
printf '5001.25 4001.00\n' > up0
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        150        260   IO-APIC   1-edge      i8042\nNMI:          5          6   Non-maskable interrupts\n LOC:       1500       2600   Local timer interrupts\n' > intr0
printf '                    CPU0       CPU1\n          HI:          2          3\n       TIMER:        150        260\n      NET_RX:         15         25\n       SCHED:       5300       6400\n' > soft0
}
fakemp3() {
printf 'cpu  500 10 300 3300 80 15 20 0 5 0\ncpu0 200 5 120 1150 30 5 7 0 2 0\ncpu1 300 5 180 2150 50 10 13 0 3 0\nintr 6000 1 2 3\n' > st0
printf '5002.25 4002.00\n' > up0
}
fakevm() {
printf 'cpu  100 10 50 1000 20 3 4 5 6 7\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 5000 1 2 3\nctxt 123456\nbtime 1\nprocesses 99\nprocs_running 3\nprocs_blocked 2\n' > st0
mount --bind st0 /proc/stat
printf 'nr_free_pages 1\npswpin 10\npswpout 20\npgpgin 3000\npgpgout 4000\npgfault 1\n' > vm0
mount --bind vm0 /proc/vmstat
printf 'MemTotal:       16000000 kB\nMemFree:         8000000 kB\nBuffers:           50000 kB\nCached:          3000000 kB\nSwapCached:            0 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nSReclaimable:     200000 kB\n' > mi0
mount --bind mi0 /proc/meminfo
}
fakevm2() {
printf 'cpu  200 20 100 1100 50 6 8 5 10 8\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 9000 1 2 3\nctxt 223456\nprocs_running 1\nprocs_blocked 0\n' > st0
printf 'nr_free_pages 1\npswpin 100\npswpout 220\npgpgin 93000\npgpgout 4400000\n' > vm0
printf 'MemTotal:       16000000 kB\nMemFree:         7000000 kB\nBuffers:           60000 kB\nCached:          3100000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1400000 kB\nSReclaimable:     300000 kB\n' > mi0
}
nmroot() {
mkdir -p fp/net fp/sys/fs
printf 'Linux version 6.1.0 (x@y) #1 SMP\n' > fp/version
printf 'cpu  1000 100 500 8000 200 50 25 0 0 0\ncpu0 1000 100 500 8000 200 50 25 0 0 0\nintr 123456 10 20 30\nctxt 987654\nbtime 1\nprocesses 4321\nprocs_running 1\n' > fp/stat
printf '0.10 0.20 0.30 2/345 6789\n' > fp/loadavg
printf 'Inter-|   Receive                                                |  Transmit\n face |bytes    packets errs drop fifo frame compressed multicast|bytes    packets errs drop fifo colls carrier compressed\n    lo: 1000000      100    0    0    0     0          0         0  1000000      100    0    0    0     0       0          0\n  eth0: 5000000    5000    0    0    0     0          0         0  2000000     2000    0    0    0     0       0          0\n' > fp/net/dev
printf 'MemTotal:       16000000 kB\nMemFree:         4000000 kB\nBuffers:          500000 kB\nCached:          2000000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nDirty:              1234 kB\nWriteback:            56 kB\nSlab:             300000 kB\n' > fp/meminfo
printf '   8       0 sda 100 0 2000 0 50 0 800 0 0 0 0\n   8       1 sda1 10 0 200 0 5 0 80 0 0 0 0\n   8       2 sda2 10 0 200 0 5 0 80 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n' > fp/diskstats
printf '3000\t0\t9000000\n' > fp/sys/fs/file-nr
}
# feedfifo FILE PREFIX N: FILE (in fp) becomes a FIFO that hands out PREFIX1.. PREFIXN, one per open
feedfifo() {
rm -f "fp/$1"
mkfifo "fp/$1"
( for i in $(seq 1 $3); do cat "$2$i" > "fp/$1"; sleep 0.05; done; sleep 30 ) &
}
# fakepid PID PPID COMM STATE UTIME STIME RSS CPU ARGS...: fp/PID with stat, cmdline, smaps
fakepid() {
d=fp/$1; mkdir -p $d
printf '%s (%s) %s %s 1 1 0 -1 0 0 0 0 0 %s %s 0 0 20 0 1 0 100 1000000 %s 0 0 0 0 0 0 0 0 0 0 0 0 0 17 %s 0 0 0 0 0\n' "$1" "$3" "$4" "$2" "$5" "$6" "$7" "$8" > $d/stat
shift 8
if [ $# -gt 0 ]; then printf '%s\0' "$@" > $d/cmdline; else : > $d/cmdline; fi
}
# toproot: fp with /proc/stat (1 cpu + 2 cpus), meminfo, loadavg and a few processes
toproot() {
mkdir -p fp
printf 'cpu  1000 100 500 8000 200 50 25 0 0 0\ncpu0 600 60 300 4000 100 30 15 0 0 0\ncpu1 400 40 200 4000 100 20 10 0 0 0\nintr 1\n' > fp/stat
printf 'MemTotal:       16000000 kB\nMemFree:         4000000 kB\nMemShared:          1000 kB\nShmem:              2000 kB\nBuffers:          500000 kB\nCached:          2000000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nDirty:              1234 kB\nWriteback:            56 kB\nAnonPages:       3000000 kB\nMapped:           400000 kB\nSlab:             300000 kB\n' > fp/meminfo
printf '0.10 0.20 0.30 2/345 6789\n' > fp/loadavg
fakepid 1 0 init S 10 5 4000 0 /sbin/init splash
fakepid 20 1 bash S 100 50 30000 1 -bash
fakepid 300 20 sleeper R 5000 1000 123456 0 /usr/bin/sleeper 100 --flag
fakepid 4000 20 kthreadd S 0 0 0 0
fakepid 55555 300 worker D 20 20 9999999 0 /opt/app/worker one two
}
toproot
fakepid 801 1 big S 1 1 100 3 /bin/big "$(head -c 600 /dev/zero | tr '\0' x)"
mount --bind fp /proc
timeout 20 bb top -bn1 -d 0.1 | awk '{print length($0)}' | sort -n | tail -1
EOS
