## nmeter shows the cpu bar with no change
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
nmroot
mount --bind fp /proc
bb nmeter -d -1  '%c|%[c5]|%3c|%[c20]' | head -n 2
EOS
## nmeter literal text only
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
nmroot
mount --bind fp /proc
bb nmeter -d -1  'hello world' | head -n 2
EOS
## nmeter memory values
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
nmroot
mount --bind fp /proc
bb nmeter -d -1  '%m %[mt] %[mf] %[md] %[mw]' | head -n 2
EOS
## nmeter swap and file descriptors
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
nmroot
mount --bind fp /proc
bb nmeter -d -1  '%s %f' | head -n 2
EOS
## nmeter rates with no change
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
nmroot
mount --bind fp /proc
bb nmeter -d -1  '%i %2i %x %p %[pn] %b' | head -n 2
EOS
## nmeter thread count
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
nmroot
mount --bind fp /proc
bb nmeter -d -1  '%[pn]' | head -n 2
EOS
## nmeter network interface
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
nmroot
mount --bind fp /proc
bb nmeter -d -1  '%[nlo]|%[neth0]|%[nnosuch]' | head -n 2
EOS
## nmeter network interface without a name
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
nmroot
mount --bind fp /proc
bb nmeter '%[n]' 2>&1 | head -2 | sed 's/BusyBox.*/BANNER/'
EOS
## nmeter interrupt number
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
nmroot
mount --bind fp /proc
bb nmeter -d -1  '%0i %1i %2i %9i' | head -n 2
EOS
## nmeter bad interrupt number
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
nmroot
mount --bind fp /proc
bb nmeter -d -1 '%[ix]' 2>&1 | head -2
EOS
## nmeter percent sign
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
nmroot
mount --bind fp /proc
bb nmeter -d -1  '100%% %%x %%%x' | head -n 2
EOS
## nmeter -r makes the line end with a carriage return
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
nmroot
mount --bind fp /proc
bb nmeter -d -1 'a%rb' | head -n 2 | od -c | head -3
EOS
## nmeter %r in the middle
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
nmroot
mount --bind fp /proc
bb nmeter -d -1 'a %r b %x' | head -n 1 | od -c | head -3
EOS
## nmeter without a format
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
nmroot
mount --bind fp /proc
bb nmeter 2>&1 | head -2 | sed 's/BusyBox.*/BANNER/'
EOS
## nmeter bad specifier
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
nmroot
mount --bind fp /proc
bb nmeter -d -1 '%z' 2>&1 | head -2 | sed 's/BusyBox.*/BANNER/'
EOS
## nmeter specifier at the end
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
nmroot
mount --bind fp /proc
bb nmeter -d -1 'abc%' 2>&1 | head -2 | sed 's/BusyBox.*/BANNER/'
EOS
## nmeter digits at the end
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
nmroot
mount --bind fp /proc
bb nmeter -d -1 'abc%12' 2>&1 | head -2 | sed 's/BusyBox.*/BANNER/'
EOS
## nmeter unterminated bracket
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
nmroot
mount --bind fp /proc
bb nmeter -d -1 '%[c5' 2>&1 | head -2 | sed 's/BusyBox.*/BANNER/'
EOS
## nmeter empty bracket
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
nmroot
mount --bind fp /proc
bb nmeter -d -1 '%[]' 2>&1 | head -2 | sed 's/BusyBox.*/BANNER/'
EOS
## nmeter bad option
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
nmroot
mount --bind fp /proc
bb nmeter -x '%c' 2>&1 | head -2 | sed 's/BusyBox.*/BANNER/'
EOS
## nmeter bad delay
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
nmroot
mount --bind fp /proc
bb nmeter -d x '%c' 2>&1 | head -2
EOS
## nmeter cpu bar size limits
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
nmroot
mount --bind fp /proc
bb nmeter -d -1  '%[c0]|%[c1]|%[c1000]' | head -n 1 | wc -c
bb nmeter -d -1  '%[c5000]' | head -n 1 | wc -c
EOS
## nmeter cpu bar size in other bases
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
nmroot
mount --bind fp /proc
bb nmeter -d -1  '%[c0x4]|%[c010]|%[cabc]' | head -n 2
EOS
## nmeter missing file gives a message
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
nmroot
rm fp/loadavg
mount --bind fp /proc
bb nmeter -d -1 '%[pn]' 2>&1 | head -n 2
EOS
## nmeter missing keys give question marks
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
nmroot
printf 'cpu 1 2\n' > fp/stat
printf 'MemTotal: 5 kB\n' > fp/meminfo
: > fp/net/dev
mount --bind fp /proc
bb nmeter -d -1  '%c %i %x %p %m %[mf] %[md] %[mt] %s %[nlo] %b' | head -n 2
EOS
## nmeter old kernel without disk statistics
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
nmroot
printf 'Linux version 2.4.37 (x)\n' > fp/version
mount --bind fp /proc
bb nmeter -d -1  '%b' | head -n 2
EOS
## nmeter old kernel with block io in stat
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
nmroot
printf 'Linux version 2.4.37 (x)\n' > fp/version
printf 'cpu  1 2 3 4\npage 100 200\nintr 1\nctxt 1\nprocesses 1\n' > fp/stat
mount --bind fp /proc
bb nmeter -d -1  '%b' | head -n 2
EOS
## nmeter without a version file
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
nmroot
rm fp/version
mount --bind fp /proc
bb nmeter -d -1  '%b' | head -n 2
EOS
## nmeter time with precision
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
nmroot
mount --bind fp /proc
bb nmeter -d -1 '%t|%0t|%1t|%3t|%6t|%9t' | head -n 1 | sed -E 's/[0-9]{2}:[0-9]{2}:[0-9]{2}(\.[0-9]+)?/T\1/g; s/\.[0-9]+/.F/g'
EOS
## nmeter zero based time with precision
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
nmroot
mount --bind fp /proc
bb nmeter -d -1 '%T|%0T|%2T' | head -n 1 | sed -E 's/\.[0-9]+/.F/g'
EOS
## nmeter -d with a period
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
nmroot
mount --bind fp /proc
bb nmeter -d 200 '%T %x' | head -n 3 | sed -E 's/[0-9]{2}:[0-9]{2}:([0-9]{2})/S\1/'
EOS
## nmeter -d 1000 timestamps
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
nmroot
mount --bind fp /proc
bb nmeter -d 1000 '%T' | head -n 2
EOS
## nmeter -d 0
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
nmroot
mount --bind fp /proc
bb nmeter -d 0 '%x' | head -n 2
EOS
## nmeter -d with a letter suffix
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
nmroot
mount --bind fp /proc
bb nmeter -d 10s '%x' 2>&1 | head -n 2
EOS
## nmeter cpu bars from changing counters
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
nmroot
printf 'cpu  1007 103 511 8040 202 51 30 0 0 0\nintr 127456 1 2\nctxt 992654\nprocesses 4324\nprocs_running 1\n' > cs1
printf 'cpu  1028 106 522 8080 204 52 35 0 0 0\nintr 139456 1 2\nctxt 997654\nprocesses 4327\nprocs_running 1\n' > cs2
printf 'cpu  1063 109 533 8120 206 53 40 0 0 0\nintr 159456 1 2\nctxt 1002654\nprocesses 4330\nprocs_running 1\n' > cs3
printf 'cpu  1112 112 544 8160 208 54 45 0 0 0\nintr 187456 1 2\nctxt 1007654\nprocesses 4333\nprocs_running 1\n' > cs4
printf 'cpu  1175 115 555 8200 210 55 50 0 0 0\nintr 223456 1 2\nctxt 1012654\nprocesses 4336\nprocs_running 1\n' > cs5
printf 'cpu  1252 118 566 8240 212 56 55 0 0 0\nintr 267456 1 2\nctxt 1017654\nprocesses 4339\nprocs_running 1\n' > cs6
printf 'cpu  1343 121 577 8280 214 57 60 0 0 0\nintr 319456 1 2\nctxt 1022654\nprocesses 4342\nprocs_running 1\n' > cs7
printf 'cpu  1448 124 588 8320 216 58 65 0 0 0\nintr 379456 1 2\nctxt 1027654\nprocesses 4345\nprocs_running 1\n' > cs8
feedfifo stat cs 8
mount --bind fp /proc
bb nmeter -d 100 '%c %[c20] %[c3]' | head -n 3
EOS
## nmeter rates from changing counters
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
nmroot
printf 'cpu  1007 103 511 8040 202 51 30 0 0 0\nintr 127456 1 2\nctxt 992654\nprocesses 4324\nprocs_running 1\n' > cs1
printf 'cpu  1028 106 522 8080 204 52 35 0 0 0\nintr 139456 1 2\nctxt 997654\nprocesses 4327\nprocs_running 1\n' > cs2
printf 'cpu  1063 109 533 8120 206 53 40 0 0 0\nintr 159456 1 2\nctxt 1002654\nprocesses 4330\nprocs_running 1\n' > cs3
printf 'cpu  1112 112 544 8160 208 54 45 0 0 0\nintr 187456 1 2\nctxt 1007654\nprocesses 4333\nprocs_running 1\n' > cs4
printf 'cpu  1175 115 555 8200 210 55 50 0 0 0\nintr 223456 1 2\nctxt 1012654\nprocesses 4336\nprocs_running 1\n' > cs5
printf 'cpu  1252 118 566 8240 212 56 55 0 0 0\nintr 267456 1 2\nctxt 1017654\nprocesses 4339\nprocs_running 1\n' > cs6
printf 'cpu  1343 121 577 8280 214 57 60 0 0 0\nintr 319456 1 2\nctxt 1022654\nprocesses 4342\nprocs_running 1\n' > cs7
printf 'cpu  1448 124 588 8320 216 58 65 0 0 0\nintr 379456 1 2\nctxt 1027654\nprocesses 4345\nprocs_running 1\n' > cs8
feedfifo stat cs 8
mount --bind fp /proc
bb nmeter -d 100 '%i %x %p' | head -n 3
EOS
## nmeter interrupt number rates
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
nmroot
printf 'cpu 1 1 1 1\nintr 100 10 7 3\n' > is1
printf 'cpu 1 1 1 1\nintr 200 40 14 24\n' > is2
printf 'cpu 1 1 1 1\nintr 300 90 21 81\n' > is3
printf 'cpu 1 1 1 1\nintr 400 160 28 192\n' > is4
printf 'cpu 1 1 1 1\nintr 500 250 35 375\n' > is5
printf 'cpu 1 1 1 1\nintr 600 360 42 648\n' > is6
printf 'cpu 1 1 1 1\nintr 700 490 49 1029\n' > is7
printf 'cpu 1 1 1 1\nintr 800 640 56 1536\n' > is8
feedfifo stat is 8
mount --bind fp /proc
bb nmeter -d 100 '%i %0i %1i %2i' | head -n 3
EOS
## nmeter counters that go backwards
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
nmroot
printf 'cpu  500 1 1 1\nintr 500\nctxt 500\nprocesses 500\n' > bs1
printf 'cpu  100 1 1 1\nintr 100\nctxt 100\nprocesses 100\n' > bs2
printf 'cpu  300 1 1 1\nintr 300\nctxt 300\nprocesses 300\n' > bs3
printf 'cpu  200 1 1 1\nintr 200\nctxt 200\nprocesses 200\n' > bs4
printf 'cpu  400 1 1 1\nintr 400\nctxt 400\nprocesses 400\n' > bs5
printf 'cpu  400 1 1 1\nintr 400\nctxt 400\nprocesses 400\n' > bs6
printf 'cpu  100 1 1 1\nintr 100\nctxt 100\nprocesses 100\n' > bs7
printf 'cpu  50 1 1 1\nintr 50\nctxt 50\nprocesses 50\n' > bs8
feedfifo stat bs 8
mount --bind fp /proc
bb nmeter -d 100 '%c %i %x %p' | head -n 4
EOS
## nmeter large rates are scaled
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
nmroot
printf 'cpu 1 1 1 1\nintr 0\nctxt 0\nprocesses 0\n' > ls1
printf 'cpu 1 1 1 1\nintr 50\nctxt 150\nprocesses 5\n' > ls2
printf 'cpu 1 1 1 1\nintr 50000\nctxt 150000\nprocesses 5000\n' > ls3
printf 'cpu 1 1 1 1\nintr 5000000\nctxt 15000000\nprocesses 500000\n' > ls4
printf 'cpu 1 1 1 1\nintr 5000000000\nctxt 15000000000\nprocesses 500000000\n' > ls5
printf 'cpu 1 1 1 1\nintr 5000000000000\nctxt 15000000000000\nprocesses 500000000000\n' > ls6
printf 'cpu 1 1 1 1\nintr 5000000000000000\nctxt 15000000000000000\nprocesses 500000000000000\n' > ls7
printf 'cpu 1 1 1 1\nintr 5000000000000000000\nctxt 15000000000000000000\nprocesses 500000000000000000\n' > ls8
feedfifo stat ls 8
mount --bind fp /proc
bb nmeter -d 100 '%i %x %p' | head -n 6
EOS
## nmeter network counters and error flags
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
nmroot
printf '  eth0: 1000 10 0 0 0 0 0 0 2000 20 0 0 0 0 0 0\n' > nd1
printf '  eth0: 4000 20 0 0 0 0 0 0 4000 40 1 0 0 0 0 0\n' > nd2
printf '  eth0: 9000 30 1 0 0 0 0 0 6000 60 1 0 0 0 0 0\n' > nd3
printf '  eth0: 16000 40 1 0 0 0 0 0 8000 80 1 0 0 0 0 0\n' > nd4
printf '  eth0: 25000 50 1 0 0 0 0 0 10000 100 1 0 0 0 0 0\n' > nd5
printf '  eth0: 36000 60 1 0 0 0 0 0 12000 120 1 0 0 0 0 0\n' > nd6
printf '  eth0: 49000 70 1 0 0 0 0 0 14000 140 1 0 0 0 0 0\n' > nd7
printf '  eth0: 64000 80 1 0 0 0 0 0 16000 160 1 0 0 0 0 0\n' > nd8
feedfifo net/dev nd 8
mount --bind fp /proc
bb nmeter -d 100 '%[neth0]' | head -n 5
EOS
## nmeter disk io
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
nmroot
printf '   8       0 sda 1 0 2000 0 50 0 800 0 0 0 0\n   8       1 sda1 10 0 99999 0 5 0 99999 0 0 0 0\n 259 0 nvme0n1 1 2 3000 4 5 6 100 8 9 10 11\n' > dk1
printf '   8       0 sda 2 0 8000 0 50 0 3200 0 0 0 0\n   8       1 sda1 10 0 99999 0 5 0 99999 0 0 0 0\n 259 0 nvme0n1 1 2 6000 4 5 6 400 8 9 10 11\n' > dk2
printf '   8       0 sda 3 0 18000 0 50 0 7200 0 0 0 0\n   8       1 sda1 10 0 99999 0 5 0 99999 0 0 0 0\n 259 0 nvme0n1 1 2 9000 4 5 6 900 8 9 10 11\n' > dk3
printf '   8       0 sda 4 0 32000 0 50 0 12800 0 0 0 0\n   8       1 sda1 10 0 99999 0 5 0 99999 0 0 0 0\n 259 0 nvme0n1 1 2 12000 4 5 6 1600 8 9 10 11\n' > dk4
printf '   8       0 sda 5 0 50000 0 50 0 20000 0 0 0 0\n   8       1 sda1 10 0 99999 0 5 0 99999 0 0 0 0\n 259 0 nvme0n1 1 2 15000 4 5 6 2500 8 9 10 11\n' > dk5
printf '   8       0 sda 6 0 72000 0 50 0 28800 0 0 0 0\n   8       1 sda1 10 0 99999 0 5 0 99999 0 0 0 0\n 259 0 nvme0n1 1 2 18000 4 5 6 3600 8 9 10 11\n' > dk6
printf '   8       0 sda 7 0 98000 0 50 0 39200 0 0 0 0\n   8       1 sda1 10 0 99999 0 5 0 99999 0 0 0 0\n 259 0 nvme0n1 1 2 21000 4 5 6 4900 8 9 10 11\n' > dk7
printf '   8       0 sda 8 0 128000 0 50 0 51200 0 0 0 0\n   8       1 sda1 10 0 99999 0 5 0 99999 0 0 0 0\n 259 0 nvme0n1 1 2 24000 4 5 6 6400 8 9 10 11\n' > dk8
feedfifo diskstats dk 8
mount --bind fp /proc
bb nmeter -d 100 '%b' | head -n 4
EOS
## nmeter memory changes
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
nmroot
printf 'MemTotal: 1000000 kB\nMemFree: 499000 kB\nBuffers: 1000 kB\nCached: 2000 kB\nSlab: 3000 kB\nSwapTotal: 100 kB\nSwapFree: 99 kB\nDirty: 7 kB\nWriteback: 1 kB\n' > mm1
printf 'MemTotal: 1000000 kB\nMemFree: 498000 kB\nBuffers: 1000 kB\nCached: 2000 kB\nSlab: 3000 kB\nSwapTotal: 100 kB\nSwapFree: 98 kB\nDirty: 14 kB\nWriteback: 2 kB\n' > mm2
printf 'MemTotal: 1000000 kB\nMemFree: 497000 kB\nBuffers: 1000 kB\nCached: 2000 kB\nSlab: 3000 kB\nSwapTotal: 100 kB\nSwapFree: 97 kB\nDirty: 21 kB\nWriteback: 3 kB\n' > mm3
printf 'MemTotal: 1000000 kB\nMemFree: 496000 kB\nBuffers: 1000 kB\nCached: 2000 kB\nSlab: 3000 kB\nSwapTotal: 100 kB\nSwapFree: 96 kB\nDirty: 28 kB\nWriteback: 4 kB\n' > mm4
printf 'MemTotal: 1000000 kB\nMemFree: 495000 kB\nBuffers: 1000 kB\nCached: 2000 kB\nSlab: 3000 kB\nSwapTotal: 100 kB\nSwapFree: 95 kB\nDirty: 35 kB\nWriteback: 5 kB\n' > mm5
printf 'MemTotal: 1000000 kB\nMemFree: 494000 kB\nBuffers: 1000 kB\nCached: 2000 kB\nSlab: 3000 kB\nSwapTotal: 100 kB\nSwapFree: 94 kB\nDirty: 42 kB\nWriteback: 6 kB\n' > mm6
printf 'MemTotal: 1000000 kB\nMemFree: 493000 kB\nBuffers: 1000 kB\nCached: 2000 kB\nSlab: 3000 kB\nSwapTotal: 100 kB\nSwapFree: 93 kB\nDirty: 49 kB\nWriteback: 7 kB\n' > mm7
printf 'MemTotal: 1000000 kB\nMemFree: 492000 kB\nBuffers: 1000 kB\nCached: 2000 kB\nSlab: 3000 kB\nSwapTotal: 100 kB\nSwapFree: 92 kB\nDirty: 56 kB\nWriteback: 8 kB\n' > mm8
feedfifo meminfo mm 8
mount --bind fp /proc
bb nmeter -d 100 '%m %[mf] %s %[md] %[mw]' | head -n 3
EOS
## nmeter thread count changes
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
nmroot
printf '0.1 0.2 0.3 1/500 99\n' > la1
printf '0.1 0.2 0.3 1/1000 99\n' > la2
printf '0.1 0.2 0.3 1/1500 99\n' > la3
printf '0.1 0.2 0.3 1/2000 99\n' > la4
printf '0.1 0.2 0.3 1/2500 99\n' > la5
printf '0.1 0.2 0.3 1/3000 99\n' > la6
printf '0.1 0.2 0.3 1/3500 99\n' > la7
printf '0.1 0.2 0.3 1/4000 99\n' > la8
feedfifo loadavg la 8
mount --bind fp /proc
bb nmeter -d 100 '%[pn]' | head -n 3
EOS
## nmeter file descriptors change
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
nmroot
printf '4000\t0\t99999\n' > fn1
printf '8000\t0\t99999\n' > fn2
printf '12000\t0\t99999\n' > fn3
printf '16000\t0\t99999\n' > fn4
printf '20000\t0\t99999\n' > fn5
printf '24000\t0\t99999\n' > fn6
printf '28000\t0\t99999\n' > fn7
printf '32000\t0\t99999\n' > fn8
feedfifo sys/fs/file-nr fn 8
mount --bind fp /proc
bb nmeter -d 100 '%f' | head -n 3
EOS
## nmeter file descriptors count wrapped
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
nmroot
printf '5\t10\t99\n' > fp/sys/fs/file-nr
mount --bind fp /proc
bb nmeter -d -1  '%f' | head -n 1
EOS
## nmeter diskstats lookalike partitions are skipped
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
nmroot
printf '1 0 hda 1 0 100 0 1 0 200 0 0 0 0\n1 1 hda1 1 0 900 0 1 0 900 0 0 0 0\n1 2 hdb 1 0 5 0 1 0 6 0 0 0 0\n1 3 hdb2 1 0 7 0 1 0 7 0 0 0 0\n' > fp/diskstats
mount --bind fp /proc
bb nmeter -d -1  '%b' | head -n 2
EOS
## nmeter a long format is cut at the buffer size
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
nmroot
mount --bind fp /proc
bb nmeter -d -1 "$(head -c 1500 /dev/zero | tr '\0' x)" | head -n 1 | wc -c
EOS
## nmeter a long cpu bar is cut at the buffer size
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
nmroot
mount --bind fp /proc
bb nmeter -d -1 '%[c1000]%[c1000]' | head -n 1 | wc -c
EOS
